const std = @import("std");
const diag = @import("diagnostic.zig");

pub const Diagnostic = diag.Diagnostic;
pub const Code = diag.Code;
pub const Severity = diag.Severity;

const VarState = struct {
    name: []const u8,
    decl_line: usize,
    decl_col: usize,
    decl_end_col: usize,
    deinited: bool = false,
    deinited_depth: usize = 0,
    deferred_deinit: bool = false,
    moved: bool = false,
    returned: bool = false,
};

const BorrowState = struct {
    name: []const u8,
    decl_line: usize,
    decl_col: usize,
    decl_end_col: usize,
    released: bool = false,
};

/// Parses Zig source via public std.zig.Ast and runs conservative local ownership checks.
/// shortcut: intraprocedural token-order scan after AST parse; does not handle complex aliasing.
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

    var borrows: std.StringHashMapUnmanaged(BorrowState) = .empty;
    defer borrows.deinit(allocator);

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
                        if (!vs.deinited and !vs.deferred_deinit and !vs.moved and !vs.returned) {
                            try results.append(allocator, .{
                                .code = .ZSAFE003,
                                .severity = .warning,
                                .file = file,
                                .line = vs.decl_line,
                                .col = vs.decl_col,
                                .end_col = vs.decl_end_col,
                                .reason = "owned handle may be missing deinit() or move()",
                                .suggestion = "add defer <var>.deinit(); or transfer ownership explicitly",
                            });
                        }
                    }
                    var bit = borrows.valueIterator();
                    while (bit.next()) |bs| {
                        if (!bs.released) {
                            try results.append(allocator, .{
                                .code = .ZSAFE006,
                                .severity = .warning,
                                .file = file,
                                .line = bs.decl_line,
                                .col = bs.decl_col,
                                .end_col = bs.decl_end_col,
                                .reason = "borrow handle may be missing release()",
                                .suggestion = "add defer <borrow>.release(); to avoid blocking mutations or leaking control block",
                            });
                        }
                    }
                    vars.clearRetainingCapacity();
                    borrows.clearRetainingCapacity();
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

        // Track `return <var>;` as ownership transfer out of function.
        if (tag == .keyword_return and i + 1 < n and token_tags[i + 1] == .identifier) {
            const ret_name = ast.tokenSlice(@intCast(i + 1));
            if (vars.getPtr(ret_name)) |vs| {
                vs.returned = true;
            }
            if (borrows.getPtr(ret_name)) |bs| {
                bs.released = true;
            }
            continue;
        }

        // Track `var/const <name> = ...` (owned init, move destination, or borrow creation)
        if ((tag == .keyword_var or tag == .keyword_const) and i + 2 < n and
            token_tags[i + 1] == .identifier and token_tags[i + 2] == .equal)
        {
            const var_name = ast.tokenSlice(@intCast(i + 1));
            const decl_start = token_starts[i + 1];
            const decl_col = colOf(source, decl_start);
            const decl_line = lineOf(source, decl_start);

            var scan = i + 3;
            var found_owned_init = false;
            var found_borrow = false;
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
                    if (isBorrowMethod(method)) {
                        found_borrow = true;
                        break;
                    }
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
                    .decl_line = decl_line,
                    .decl_col = decl_col,
                    .decl_end_col = decl_col + var_name.len,
                });
            } else if (found_borrow) {
                try borrows.put(allocator, var_name, .{
                    .name = var_name,
                    .decl_line = decl_line,
                    .decl_col = decl_col,
                    .decl_end_col = decl_col + var_name.len,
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
            const start = token_starts[i];
            const line = lineOf(source, start);
            const col = colOf(source, start);
            const end_col = col + recv.len + 1 + method.len;

            if (isUnsafeMethod(method)) {
                try results.append(allocator, .{
                    .code = .ZSAFE004,
                    .severity = .warning,
                    .file = file,
                    .line = line,
                    .col = col,
                    .end_col = end_col,
                    .reason = "unsafe escape bypasses zsafe lifetime or borrow tracking",
                    .suggestion = "audit caller lifetime contract and minimize unsafe scope",
                });
            }

            if (borrows.getPtr(recv)) |bs| {
                if (std.mem.eql(u8, method, "release")) {
                    bs.released = true;
                }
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
                            .col = col,
                            .end_col = end_col,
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
                            .col = col,
                            .end_col = end_col,
                            .reason = "possible use-after-free: handle accessed after deinit()",
                            .suggestion = "avoid accessing handle after deinit() or verify ownership lifetime",
                        });
                    } else if (vs.moved) {
                        try results.append(allocator, .{
                            .code = .ZSAFE005,
                            .severity = .warning,
                            .file = file,
                            .line = line,
                            .col = col,
                            .end_col = end_col,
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
        "Pool",
        "Channel",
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

fn isBorrowMethod(name: []const u8) bool {
    return std.mem.eql(u8, name, "borrow") or
        std.mem.eql(u8, name, "borrowMut") or
        std.mem.eql(u8, name, "borrowSlice") or
        std.mem.eql(u8, name, "borrowValue");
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

fn colOf(source: []const u8, offset: usize) usize {
    const end = @min(offset, source.len);
    var col: usize = 0;
    var i = end;
    while (i > 0) {
        i -= 1;
        if (source[i] == '\n') break;
        col += 1;
    }
    return col;
}

test "detects ZSAFE001 use after deinit with exact col range" {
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
    try std.testing.expectEqual(@as(usize, 4), ds[0].line);
    try std.testing.expectEqual(@as(usize, 12), ds[0].col);
    try std.testing.expectEqual(@as(usize, 17), ds[0].end_col);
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

test "detects ZSAFE006 missing borrow release and ignores defer release" {
    const bad: [:0]const u8 =
        \\fn bad(a: anytype) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    defer x.deinit() catch {};
        \\    var b = try x.borrow();
        \\    _ = try b.get();
        \\}
    ;
    const ds_bad = try analyzeSource(std.testing.allocator, "b.zig", bad);
    defer std.testing.allocator.free(ds_bad);
    try std.testing.expectEqual(@as(usize, 1), ds_bad.len);
    try std.testing.expectEqual(Code.ZSAFE006, ds_bad[0].code);

    const good: [:0]const u8 =
        \\fn good(a: anytype) !void {
        \\    var x = try Owned(i32).init(a, 1);
        \\    defer x.deinit() catch {};
        \\    var b = try x.borrow();
        \\    defer b.release();
        \\    _ = try b.get();
        \\}
    ;
    const ds_good = try analyzeSource(std.testing.allocator, "b.zig", good);
    defer std.testing.allocator.free(ds_good);
    try std.testing.expectEqual(@as(usize, 0), ds_good.len);
}

test "return x suppresses ZSAFE003 ownership leak warning" {
    const src: [:0]const u8 =
        \\fn make(a: anytype) !Owned(i32) {
        \\    var x = try Owned(i32).init(a, 1);
        \\    return x;
        \\}
    ;
    const ds = try analyzeSource(std.testing.allocator, "r.zig", src);
    defer std.testing.allocator.free(ds);
    try std.testing.expectEqual(@as(usize, 0), ds.len);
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

test "tracks Pool and Channel for ZSAFE003" {
    const src: [:0]const u8 =
        \\fn f(a: anytype) !void {
        \\    var p = Pool(i32).init(a);
        \\    _ = try p.insert(1);
        \\}
    ;
    const ds = try analyzeSource(std.testing.allocator, "p.zig", src);
    defer std.testing.allocator.free(ds);
    try std.testing.expectEqual(@as(usize, 1), ds.len);
    try std.testing.expectEqual(Code.ZSAFE003, ds[0].code);
}
