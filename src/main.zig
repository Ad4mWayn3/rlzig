const Editor = @import("Editor.zig");
const Platformer = @import("Platformer.zig");
const rlzig = @import("root.zig");
const std = @import("std");
const rl: type = rlzig.rl;
const rgui: type = rlzig.rgui;

const allocator = std.heap.page_allocator;
var editor: Editor = undefined;
var platformer: Platformer = undefined;
var printBuffer: [0x200]u8 = undefined;

pub fn _main() !void {
    var prng = std.Random.DefaultPrng.init(undefined);
    const rand = prng.random();

    rl.initWindow(1920, 1080, "ziggy");
    defer rl.closeWindow();

    while (!rl.windowShouldClose()) {
        rl.beginDrawing();
        rl.clearBackground(.black);

        for (0..7500) |_| {
            const v = rl.Vector2.init(rand.float(f32), rand.float(f32))
                .multiply(.init(1920, 1080));
            rl.drawTriangle(v, v.add(.init(-30, -30)), v.add(.init(-60, 0)), .white);
        }

        rl.drawFPS(30, 30);
        rl.endDrawing();
    }
}

pub fn main() !void {
    rl.setTraceLogLevel(.warning);
    rl.setExitKey(.null);
    rl.setTargetFPS(60);
    rl.initWindow(800, 600, "rlzig!");
    defer rl.closeWindow();
    rl.setWindowPosition(80, 80);

    {
        const m = rl.getCurrentMonitor();
        var x = @Vector(2, i32){ rl.getMonitorWidth(m), rl.getMonitorHeight(m) };
        x *= [_]i32{4} ** 2;
        x /= [_]i32{5} ** 2;
        rl.traceLog(.info, "calculated resolution: %dx%d\n", .{ x[0], x[1] });
        rl.setWindowSize(x[0], x[1]);
    }

    try editor.init(allocator);
    defer editor.deinit();
    try platformer.init(allocator, editor.map.items, editor.materials.items, &printBuffer);
    defer platformer.deinit();

    rgui.setStyle(.default, .{ .default = .text_size }, 21);
    var mode: enum(u2) { platformer, editor } = .editor;

    while (!rl.windowShouldClose()) {
        if (rl.isKeyPressed(.tab)) {
            const len: usize =
                comptime @typeInfo(@TypeOf(mode)).@"enum".fields.len;
            mode = @enumFromInt((@intFromEnum(mode) +% 1) % len);
            if (mode == .platformer) {
                platformer.map = editor.map.items;
                platformer.prop_materials = editor.materials.items;
            }
        }

        rl.clearBackground(.black);
        rl.beginDrawing();
        rl.drawFPS(30, 400);
        if (mode == .editor) try editor.draw(&platformer.player) else platformer.draw();

        const delta = rl.getFrameTime();
        if (mode == .editor) try editor.update(delta) else try platformer.update(delta);
        rl.endDrawing();
    }
}
