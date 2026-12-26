const std = @import("std");
const diag = @import("diagnostic.zig");

pub const Diagnostic = diag.Diagnostic;
pub const Code = diag.Code;
pub const Severity = diag.Severity;

const VarState = struct {
    name: []const u8,
    decl_line: usize,
    deinited: bool = false,
    deinited_depth: usize = 0,
    deferred_deinit: bool = false,
    moved: bool = false,
};

/// Parses Zig source via public std.zig.Ast and runs conservative local ownership checks.
/// shortcut: intraprocedural token-order scan after AST parse; does not handle branches or aliasing.
pub fn analyzeSource(
    allocator: std.mem.Allocator,
    file: []const u8,
    source: [:0]const u8,
) ![]Diagnostic {
    var ast = try std.zig.Ast.parse(allocator, source, .{ .mode = .zig });
    defer ast.deinit(allocator);

    if (ast.errors.len > 0) return error.ParseError;

    var results: std.ArrayList(Diagnostic) = .empty;
    errdefer results.deinit(allocator);

    var vars: std.StringHashMapUnmanaged(VarState) = .empty;
    defer vars.deinit(allocator);

    const token_tags = ast.tokens.items(.tag);
    const token_starts = ast.tokens.items(.start);
    const n = token_tags.len;

    var brace_depth: usize = 0;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const tag = token_tags[i];
        switch (tag) {
            .l_brace => {
                brace_depth += 1;
                continue;
            },
            .r_brace => {
                if (brace_depth > 0) brace_depth -= 1;
                if (brace_depth == 0) {
                    var it = vars.valueIterator();
                    while (it.next()) |vs| {
                        if (!vs.deinited and !vs.deferred_deinit and !vs.moved) {
                            try results.append(allocator, .{
                                .code = .ZSAFE003,
                                .severity = .warning,
                                .file = file,
                                .line = vs.decl_line,
                                .reason = "owned handle may be missing deinit() or move()",
                                .suggestion = "add defer <var>.deinit(); or transfer ownership explicitly",
                            });
                        }
                    }
                    vars.clearRetainingCapacity();
                } else {
                    // Exiting a nested branch (e.g., if/else): clear branch-local deinit state
                    // so code after `if (cond) { x.deinit(); return; }` isn't flagged falsely.
                    var it = vars.valueIterator();
                    while (it.next()) |vs| {
                        if (vs.deinited and vs.deinited_depth > brace_depth) {
                            vs.deinited = false;
                            vs.deinited_depth = 0;
                        }
                    }
                }
                continue;
            },
            else => {},
        }

        if (brace_depth == 0) continue;

        // Track `var/const <name> = ... .init(` (matches Owned, Scope, SafeArray, SafeMap, etc.)
        if ((tag == .keyword_var or tag == .keyword_const) and i + 2 < n and
            token_tags[i + 1] == .identifier and token_tags[i + 2] == .equal)
        {
            const var_name = ast.tokenSlice(@intCast(i + 1));
            var scan = i + 3;
            var found_owned_init = false;
            while (scan + 2 < n and token_tags[scan] != .semicolon) : (scan += 1) {
                if (token_tags[scan] == .identifier and
                    token_tags[scan + 1] == .period and
                    token_tags[scan + 2] == .identifier)
                {
                    const method = ast.tokenSlice(@intCast(scan + 2));
                    const recv = ast.tokenSlice(@intCast(scan));
                    if ((std.mem.eql(u8, method, "init") or std.mem.eql(u8, method, "initWithDeinit")) and
                        isTrackedTypeName(recv))
                    {
                        found_owned_init = true;
                        break;
                    }
                    if (std.mem.eql(u8, method, "move")) {
                        if (vars.getPtr(recv)) |src_vs| {
                            src_vs.moved = true;
                            found_owned_init = true;
                            break;
                        }
                    }
                    // Also handle `Owned(T).init` / `SafeArray(T).init` where `)` precedes `.init`.
                }
                if (token_tags[scan] == .r_paren and
                    scan + 2 < n and
                    token_tags[scan + 1] == .period and
                    token_tags[scan + 2] == .identifier)
                {
                    const method = ast.tokenSlice(@intCast(scan + 2));
                    if (std.mem.eql(u8, method, "init") or std.mem.eql(u8, method, "initWithDeinit")) {
                        if (hasTrackedTypeBefore(ast, token_tags, i + 3, scan)) {
                            found_owned_init = true;
                            break;
                        }
                    }
                }
            }
            if (found_owned_init) {
                try vars.put(allocator, var_name, .{
                    .name = var_name,
                    .decl_line = lineOf(source, token_starts[i + 1]),
                });
            }
            continue;
        }

        // Track `<name>.<method>(`
        if (tag == .identifier and i + 2 < n and
            token_tags[i + 1] == .period and
            token_tags[i + 2] == .identifier)
        {
            const recv = ast.tokenSlice(@intCast(i));
            const method = ast.tokenSlice(@intCast(i + 2));
            const is_deferred = (i > 0 and token_tags[i - 1] == .keyword_defer);
            const line = lineOf(source, token_starts[i]);

            if (isUnsafeMethod(method)) {
                try results.append(allocator, .{
                    .code = .ZSAFE004,
                    .severity = .warning,
                    .file = file,
                    .line = line,
                    .reason = "unsafe escape bypasses zsafe lifetime or borrow tracking",
                    .suggestion = "audit caller lifetime contract and minimize unsafe scope",
                });
            }

            if (vars.getPtr(recv)) |vs| {
                if (std.mem.eql(u8, method, "deinit")) {
                    if (is_deferred) {
                        vs.deferred_deinit = true;
                    } else if (vs.deinited) {
                        try results.append(allocator, .{
                            .code = .ZSAFE002,
                            .severity = .warning,
                            .file = file,
                            .line = line,
                            .reason = "possible double-free: deinit() called more than once",
                            .suggestion = "ensure ownership is freed exactly once",
                        });
                    } else {
                        vs.deinited = true;
                        vs.deinited_depth = brace_depth;
                    }
                } else if (std.mem.eql(u8, method, "move")) {
                    vs.moved = true;
                } else if (isUseMethod(method)) {
                    if (vs.deinited) {
                        try results.append(allocator, .{
                            .code = .ZSAFE001,
                            .severity = .warning,
                            .file = file,
                            .line = line,
                            .reason = "possible use-after-free: handle accessed after deinit()",
                            .suggestion = "avoid accessing handle after deinit() or verify ownership lifetime",
                        });
                    } else if (vs.moved) {
                        try results.append(allocator, .{
                            .code = .ZSAFE005,
                            .severity = .warning,
                            .file = file,
                            .line = line,
                            .reason = "possible use after move: handle accessed after move()",
                            .suggestion = "use the returned owner handle instead of the moved variable",
                        });
                    }
                }
            }
        }
    }

    return results.toOwnedSlice(allocator);
}

fn isTrackedTypeName(name: []const u8) bool {
    const tracked = [_][]const u8{
        "Owned",
        "Scope",
        "SafeArray",
        "SafeString",
        "SafeBuffer",
        "SafeList",
        "SafeMap",
        "Resource",
    };
    for (tracked) |t| {
        if (std.mem.eql(u8, name, t)) return true;
    }
    return false;
}

fn hasTrackedTypeBefore(
    ast: std.zig.Ast,
    token_tags: []const std.zig.Token.Tag,
    start: usize,
    end: usize,
) bool {
    var k = start;
    while (k < end) : (k += 1) {
        if (token_tags[k] == .identifier and isTrackedTypeName(ast.tokenSlice(@intCast(k)))) {
            return true;
        }
    }
    return false;
}

fn isUnsafeMethod(name: []const u8) bool {
    return std.mem.endsWith(u8, name, "Unsafe");
}

fn isUseMethod(name: []const u8) bool {
    return std.mem.eql(u8, name, "get") or
        std.mem.eql(u8, name, "getMut") or
        std.mem.eql(u8, name, "borrow") or
        std.mem.eql(u8, name, "borrowMut");
}

fn lineOf(source: []const u8, offset: usize) usize {
    var line: usize = 1;
    const end = @min(offset, source.len);
    for (source[0..end]) |c| {
        if (c == '\n') line += 1;
    }
    return line;
}

test "detects ZSAFE001 use after deinit" {
    const src: [:0]const u8 =
        \\fn bad(a: anytype) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    try x.deinit();
        \\    _ = try x.get();
        \\}
    ;
    const ds = try analyzeSource(std.testing.allocator, "t.zig", src);
    defer std.testing.allocator.free(ds);
    try std.testing.expectEqual(@as(usize, 1), ds.len);
    try std.testing.expectEqual(Code.ZSAFE001, ds[0].code);
}

test "detects ZSAFE002 double deinit" {
    const src: [:0]const u8 =
        \\fn bad(a: anytype) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    try x.deinit();
        \\    try x.deinit();
        \\}
    ;
    const ds = try analyzeSource(std.testing.allocator, "t.zig", src);
    defer std.testing.allocator.free(ds);
    try std.testing.expectEqual(@as(usize, 1), ds.len);
    try std.testing.expectEqual(Code.ZSAFE002, ds[0].code);
}

test "detects ZSAFE003 missing cleanup and ignores defer deinit" {
    const bad: [:0]const u8 =
        \\fn bad(a: anytype) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    _ = try x.get();
        \\}
    ;
    const ds_bad = try analyzeSource(std.testing.allocator, "t.zig", bad);
    defer std.testing.allocator.free(ds_bad);
    try std.testing.expectEqual(@as(usize, 1), ds_bad.len);
    try std.testing.expectEqual(Code.ZSAFE003, ds_bad[0].code);

    const good: [:0]const u8 =
        \\fn good(a: anytype) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    defer x.deinit() catch {};
        \\    _ = try x.get();
        \\}
    ;
    const ds_good = try analyzeSource(std.testing.allocator, "t.zig", good);
    defer std.testing.allocator.free(ds_good);
    try std.testing.expectEqual(@as(usize, 0), ds_good.len);
}

test "detects ZSAFE004 unsafe escape" {
    const src: [:0]const u8 =
        \\fn f(x: anytype) !void {
        \\    _ = try x.asRawUnsafe();
        \\}
    ;
    const ds = try analyzeSource(std.testing.allocator, "t.zig", src);
    defer std.testing.allocator.free(ds);
    try std.testing.expectEqual(@as(usize, 1), ds.len);
    try std.testing.expectEqual(Code.ZSAFE004, ds[0].code);
}

test "detects ZSAFE005 use after move" {
    const src: [:0]const u8 =
        \\fn f(a: anytype) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    var y = try x.move();
        \\    defer y.deinit() catch {};
        \\    _ = try x.get();
        \\}
    ;
    const ds = try analyzeSource(std.testing.allocator, "t.zig", src);
    defer std.testing.allocator.free(ds);
    try std.testing.expectEqual(@as(usize, 1), ds.len);
    try std.testing.expectEqual(Code.ZSAFE005, ds[0].code);
}

test "syntax error returns ParseError" {
    const src: [:0]const u8 = "fn broken( {";
    try std.testing.expectError(error.ParseError, analyzeSource(std.testing.allocator, "b.zig", src));
}

test "tracks move destination for ZSAFE003" {
    const src: [:0]const u8 =
        \\fn f(a: anytype) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    var y = try x.move();
        \\    _ = try y.get();
        \\}
    ;
    const ds = try analyzeSource(std.testing.allocator, "m.zig", src);
    defer std.testing.allocator.free(ds);
    try std.testing.expectEqual(@as(usize, 1), ds.len);
    try std.testing.expectEqual(Code.ZSAFE003, ds[0].code);
    try std.testing.expectEqual(@as(usize, 3), ds[0].line);
}

test "branch-local deinit does not falsely flag access after block exit" {
    const src: [:0]const u8 =
        \\fn f(a: anytype, cond: bool) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    defer x.deinit() catch {};
        \\    if (cond) {
        \\        try x.deinit();
        \\        return;
        \\    }
        \\    _ = try x.get();
        \\}
    ;
    const ds = try analyzeSource(std.testing.allocator, "b.zig", src);
    defer std.testing.allocator.free(ds);
    try std.testing.expectEqual(@as(usize, 0), ds.len);
}
