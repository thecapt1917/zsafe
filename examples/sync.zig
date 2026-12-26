const std = @import("std");
const zsafe = @import("zsafe");

pub fn main() !void {
    var gpa: std.heap.DebugAllocator(.{}) = .init;
    defer _ = gpa.deinit();
    const alloc = gpa.allocator();

    const SharedCounter = zsafe.Shared(zsafe.RwLock(usize));
    var counter = try SharedCounter.init(alloc, zsafe.RwLock(usize).init(0));
    defer counter.release();

    const Worker = struct {
        fn run(arc: SharedCounter) void {
            var h = arc;
            defer h.release();
            const rw = h.get() catch return;
            var w = @constCast(rw).writeLock();
            defer w.unlock();
            const p = w.getMut() catch return;
            p.* += 1;
        }
    };

    const t1 = try std.Thread.spawn(.{}, Worker.run, .{try counter.clone()});
    const t2 = try std.Thread.spawn(.{}, Worker.run, .{try counter.clone()});
    t1.join();
    t2.join();

    var r = @constCast(try counter.get()).readLock();
    defer r.unlock();
    std.debug.print("sync example ok: count={d}\n", .{(try r.get()).*});
}
