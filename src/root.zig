pub const std: type = @import("std");
pub const rl: type = @import("raylib");
pub const rgui: type = @import("raygui");

pub const InputDevice = enum { mouse, keyboard, gamepad };
pub const HardwareInput = union(InputDevice) {
    pub const State = enum { up, down, pressed, released };
    mouse: rl.MouseButton,
    keyboard: rl.KeyboardKey,
    gamepad: struct {button: rl.GamepadButton, id: i32},
    pub fn is(self: HardwareInput, state: State) bool { return switch (state) {
        .up => !self.is(.down),
        .down => switch (self) {
            .mouse => |mb| rl.isMouseButtonDown(mb),
            .keyboard => |k| rl.isKeyDown(k),
            .gamepad => |gp| rl.isGamepadButtonDown(gp.id, gp.button),
        },
        .pressed => switch (self) {
            .mouse => |mb| rl.isMouseButtonPressed(mb),
            .keyboard => |k| rl.isKeyPressed(k),
            .gamepad => |gp| rl.isGamepadButtonPressed(gp.id, gp.button),
        },
        .released => switch (self) {
            .mouse => |mb| rl.isMouseButtonReleased(mb),
            .keyboard => |k| rl.isKeyReleased(k),
            .gamepad => |gp| rl.isGamepadButtonReleased(gp.id, gp.button),
        },
    };}
};

/// Axis-aligned rectangular grid. Safe variants guarantee:
/// - `spacing` is strictly positive
/// - `offset` is non-negative and less than `spacing` on each axis
pub const Grid2D = struct {
    spacing: rl.Vector2,
    offset: rl.Vector2,

    const Invalid = error {
        NonPositiveSpacing,
        LongOffset,
    };

    pub fn checkValid(self: @This()) bool {
        const spacing, const offset = .{self.spacing, self.offset};
        return spacing.x > 0 and spacing.y > 0
            and @abs(offset.x) <= spacing.x and @abs(offset.y) <= spacing.y;
    }

    pub fn initSquare(spacing: f32, offset: rl.Vector2) Invalid!@This() {
        return .init(.init(spacing,spacing), offset);
    }

    pub fn init(spacing: rl.Vector2, offset: rl.Vector2
    ) Invalid!@This() {
        if (spacing.x <= 0 or spacing.y <= 0) return Invalid.NonPositiveSpacing;
        return .{
            .spacing = spacing,
            .offset = .{ .x = @mod(offset.x, spacing.x), .y = @mod(offset.y, spacing.y) },
        };
    }

    pub fn initUnsafe(spacing: rl.Vector2, offset: rl.Vector2) @This() {
        std.debug.assert(spacing.x > 0 and spacing.y > 0
            and @abs(offset.x) <= spacing.x and @abs(offset.y) <= spacing.y);
        return .{ .offset = offset, .spacing = spacing };
    }

    pub fn draw(self: @This(), viewport: rl.Rectangle,
        color: rl.Color, thick: f32
    ) void {
        std.debug.assert(self.checkValid());
        const sp, const vp = .{self.spacing,viewport};
        //const ofs = self.offset;
        var x, var y = .{sp.x*@floor(vp.x/sp.x), sp.y*@floor(vp.y/sp.y)};


        while (x < vp.x+vp.width): (x += sp.x)
            rl.drawLineEx(.{.x=x,.y=vp.y},.{.x=x,.y=vp.y+vp.height}, thick, color);
        while (y < vp.y+vp.height): (y += sp.y)
            rl.drawLineEx(.{.x=vp.x,.y=y},.{.x=vp.x+vp.width,.y=y}, thick, color);
    }

    pub fn alignRec(self: @This(), rec: rl.Rectangle) rl.Rectangle {
        if (rec.width * rec.height == 0) return rec;
        const x, const y, const w, const h = .{rec.x, rec.y, rec.width, rec.height};
        const p1 = self.tileAt(.init(x,y));
        var p2 = self.tileAt(.init(x+w, y+h));
        if (@mod(x,self.spacing.x) == 0) p2.width = 0;
        if (@mod(y,self.spacing.y) == 0) p2.height = 0;

        return rectangleTipTail(.init(p1.x,p1.y),
            //.init(p2.x+p2.width,p2.y+p2.height)
            .init(p1.x+rec.width, p1.y+rec.height),
        );
    }

    pub fn alignAndFitRec(self: @This(), rec: rl.Rectangle) rl.Rectangle {
        if (rec.width * rec.height == 0) return rec;
        const x, const y, const w, const h = .{rec.x, rec.y, rec.width, rec.height};
        const p1 = self.tileAt(.init(x,y));
        var p2 = self.tileAt(.init(x+w, y+h));
        if (@mod(x,self.spacing.x) == 0) p2.width = 0;
        if (@mod(y,self.spacing.y) == 0) p2.height = 0;

        return rectangleTipTail(.init(p1.x,p1.y),
            .init(p2.x+p2.width,p2.y+p2.height));
    }

    pub fn intersectionAt(self: @This(), p: rl.Vector2, offset: rl.Vector2
    ) rl.Vector2 {
        _ = offset;
        var x, var y = .{p.x/self.spacing.x, p.y/self.spacing.y};
        const xmin, const xmax = .{@floor(x), @ceil(x)};
        const ymin, const ymax = .{@floor(y), @ceil(y)};
        x = if (@abs(xmin-p.x) <= @abs(xmax-p.x)) xmin else xmax;
        y = if (@abs(ymin-p.y) <= @abs(ymax-p.y)) ymin else ymax;
        return .init(x,y);
    }

    pub fn tileAt(self: @This(), p: rl.Vector2) rl.Rectangle {
        const x, const y = .{@floor(p.x/self.spacing.x),
            @floor(p.y/self.spacing.y)};
        const newP = rl.Vector2.init(self.spacing.x*x,self.spacing.y*y)
            .add(self.offset);
        return .init(newP.x,newP.y,self.spacing.x,self.spacing.y);
    }

    pub fn origin(self: @This()) rl.Vector2 {
        return .init(self.viewport.x, self.viewport.y);
    }
};

pub const DeadzoneCamera2D = struct {
    cam: *rl.Camera2D,
    deadzone: *rl.Rectangle,

    /// smoothly slides towards `p` if it lies outside of the deadzone
    pub fn follow(self: @This(), p: rl.Vector2, delta: f32) void {
        if (!rl.checkCollisionPointRec(p, self.deadzone.*)) {
            const v = recVecMTV(p, self.deadzone.*).scale(delta*8.0);
            self.deadzone.x += v.x;
            self.deadzone.y += v.y;
            self.cam.target = rl.Vector2.init(self.deadzone.x, self.deadzone.y)
                .add(rl.Vector2.init(self.deadzone.width,self.deadzone.height)
                    .scale(0.5)
                );
        }
    }
};

pub const Player = struct {
    x: f32, y: f32,
    vel: rl.Vector2,
    size: rl.Vector2,
    orientation: enum {horizontal, vertical},

    /// Max distance the player hitbox shall be shifted for certain edge cases
    pub fn maxFixShiftLength(self: @This()) f32 {
        const min, const max = minMax(self.size.x, self.size.y);

        // given rectangles R and T, if R is a 90 degree rotation of T around
        // T's center, this is the distance between R and T's corners
        // along either the x or y axis.
        return (max - min) / 2;
    }

    pub fn shifted(self: @This(), v: rl.Vector2) @This() {
        return .{
            .size = self.size,
            .vel = self.vel,
            .x = self.x + v.x,
            .y = self.y + v.y,
            .orientation = self.orientation,
        };

    }

    pub fn draw(self: @This()) void {
        rl.drawRectangleRec(self.rectangle(), .white);
    }

    pub fn fixRotateCollision(self: *@This(), rec: rl.Rectangle) void {
        const prec = self.rectangle();
        const colliding = rl.checkCollisionRecs;
        std.debug.assert(colliding(prec, rec));
        switch (self.orientation) {
        .horizontal => {

        },
        .vertical => {

        },
        }
    }

    pub fn rectangle(self: @This()) rl.Rectangle {
        var x, var y, var w, var h = .{self.x, self.y,
            self.size.x, self.size.y};
        if (self.orientation == .horizontal) {
            x, y = .{x - (h-w)/2.0, y + (h-w)/2.0};
            std.mem.swap(f32, &w, &h);
        }
        return .{
            .x = x,
            .y = y,
            .width = w,
            .height = h,
        };
    }

    pub fn center(self: @This()) rl.Vector2 {
        const r = self.rectangle();
        return .{ .x = r.x + r.width/2.0,
            .y = r.y + r.height/2.0};
    }

    pub fn pos(self: *@This()) rl.Vector2 { return .{.x = self.x, .y = self.y};}
};

pub fn EnumMap(EnumKey: type, Value: type) type {
    return struct {
    const Self = @This();
    pub const count = @typeInfo(EnumKey).@"enum".fields.len;
    pub const Pair = struct {EnumKey, Value};

    values: [count]Value,

    pub fn new(pairs: *const [count]Pair) Self {
        var self: Self = undefined;
        inline for (pairs) |pair| {
            const key, const value = pair;
            self.values[@intFromEnum(key)] = value;
        }
        return self;
    }

    pub fn at(self: *Self, key: EnumKey) Value {
        return self.values[@intFromEnum(key)];
    }

    pub fn @"&"(self: *Self, key: EnumKey) *Value {
        return &self.values[@intFromEnum(key)];
    }
    };
}

pub const BlobArchive = struct {
    buffer: []align(@alignOf(u64)) const u8,
    offset_table: []const u64,

    /// Parses a contiguous buffer as a blob archive and extracts the table
    /// of offsets. Uses the first `@sizeOf(usize)` bytes as the length of
    /// the offset table and assumes the contents start immediately after.
    pub fn parseOffsetTable(buffer: []const u8) []align(1) const u64 {
        // where the offset table begins
        const table_offset: u64 = @sizeOf(u64);
        const table_len = std.mem.bytesAsValue(u64, buffer[0..table_offset]).*;
        // pointer to the raw data of the table
        const table_ptr: [*]const u8 = buffer.ptr + table_offset;
        return @as([*]const align(1) u64, @ptrCast(table_ptr))[0..table_len];
    }

    /// Constructs the blob archive as specified by the buffer. Assumes the first
    /// `@sizeOf(usize)` bytes are the length of the `offset_table: []const usize`,
    /// which is assumed to be placed immediately after.
    pub fn initBuffer(buffer: []align(@alignOf(u64)) const u8) @This() {
        return .{
            .buffer = buffer,
            .offset_table = @alignCast(@call(.always_inline, parseOffsetTable,
                .{buffer})),
        };
    }

    pub fn getBlob(this: @This(), i: u64) []const u8 {
        std.debug.assert(i < this.offset_table.len);
        const end = if (i+1 == this.offset_table.len) this.buffer.len
            else this.offset_table[i+1];
        return this.buffer[this.offset_table[i]..end];
    }

    pub fn initBlobs(allocator: std.mem.Allocator, blobs: []const []const u8
    ) std.mem.Allocator.Error!@This() {
        // compute the total size of the archive
        const table_start = @sizeOf(usize);
        const data_offset = table_start + blobs.len * @sizeOf(u64);
        var size: usize = data_offset;
        for (blobs) |blob| size += blob.len;

        var res = try allocator.alignedAlloc(u8, .of(u64), size);

        std.mem.bytesAsValue(usize, res.ptr).* = blobs.len;
        //std.debug.assert(std.mem.bytesAsValue(usize, &res).& == size);
        var offset_table = @as([*]u64,
            @ptrCast(@alignCast(res.ptr + table_start))
        )[0..blobs.len];
        std.debug.assert(@intFromPtr(offset_table.ptr) < @intFromPtr(res.ptr
            + res.len));

        // pack each blob into the `res` buffer
        var offset = data_offset;
        for (blobs, 0..) |blob, i| {
            offset_table[i] = offset;
            @memcpy(res[offset..][0..blob.len], blob);
            offset += blob.len;
        }

        return .{
            .buffer = res,
            .offset_table = offset_table,
        };
    }

    pub fn deinit(this: @This(), allocator: std.mem.Allocator) void {
        allocator.free(this.buffer);
    }
};

test BlobArchive {
        const testing = std.testing;
        const allocator = testing.allocator;

        const blobs = [3][]const u8{&.{1,3,5,7,9}, &.{0,2,4,6,8}, &.{100,101,102}};
        const archive = try BlobArchive.initBlobs(allocator, blobs[0..]);
        defer archive.deinit(allocator);
        try testing.expectEqual(3, archive.offset_table.len);

        for (0..3) |i|
            try testing.expectEqualSlices(u8, blobs[i], archive.getBlob(i));

        // const offset_table = BlobArchive.parseOffsetTable(archive.buffer);
        // for (offset_table, archive.offset_table) |e1, e2|
        //     try testing.expectEqual(e1,e2);
}

fn bestAlignment(address_value: usize) usize {
    var alignment: usize = 1;
    while (address_value % alignment == 0) alignment *= 2;
    return alignment;
}

/// Minimum translation vector. Smallest trajectory `rec` should travel to
/// "meet" `v`. Assumes `v` is outside of `rec`
fn recVecMTV(v: rl.Vector2, rec: rl.Rectangle) rl.Vector2 {
    const clamp = std.math.clamp;
    return v.subtract(.{.x = clamp(v.x, rec.x, rec.x+rec.width),
        .y = clamp(v.y, rec.y, rec.y+rec.width)});
}

pub inline fn isInRectangle(rec: rl.Rectangle, v: rl.Vector2) bool {
    return v.x >= rec.x and v.x <= rec.x + rec.width and v.y >= rec.y
        and v.y <= rec.y + rec.height;
}

pub inline fn rectangleV(v: rl.Vector2, u: rl.Vector2) rl.Rectangle {
    return rl.Rectangle{
        .x = v.x,
        .y = v.y,
        .width = u.x,
        .height = u.y,
    };
}

pub inline fn rectangleTipTail(v: rl.Vector2, u: rl.Vector2) rl.Rectangle {
    return rl.Rectangle{ .x = @min(v.x, u.x), .y = @min(v.y, u.y),
        .width = @abs(u.x - v.x), .height = @abs(u.y - v.y) };
}

/// Signed distance from `x` to `inter`
fn sdInterval(x: f32, inter: [2]f32) f32 {
    std.debug.assert(@min(inter[0], inter[1]) == inter[0]);
    return (x-inter[0]) - (inter[0]-inter[1])/2.0;
}

pub fn screenV() rl.Vector2 { return .{
	.x = @floatFromInt(rl.getScreenWidth()),
	.y = @floatFromInt(rl.getScreenHeight()),
};}

/// Draws a vector with specified thickness and `color` in the center of
/// the screen. Should be called outside of a `Mode2D` context.
pub fn drawVecCentered(thick: f32, color: rl.Color, vec: rl.Vector2) void {
    const origin = screenV().scale(0.5);
	rl.drawLineEx(origin, origin.add(vec), thick, color);
}

pub fn translate(comptime T: type, v: rl.Vector2, x: T) T {
    var x_new = x;
    x_new.x += v.x;
    x_new.y += v.y;
    return x_new;
}

/// returns the upper left, upper right, lower left and lower right points of
/// `rec` respectively.
pub fn recPoints(rec: rl.Rectangle) [4]rl.Vector2 {
    const x, const y, const w, const h = .{rec.x, rec.y, rec.width, rec.height};
    return .{.{.x=x,.y=y},.{.x=x+w,.y=y},.{.x=x,.y=y+h},.{.x=x+w,.y=y+h}};
}

/// Amount of intersection between two intervals. Negative if none. Asserts
/// that the lower bound is strictly smaller than the upper bound for both
/// intervals.
pub fn intersection(Num: type,
    x: struct{Num,Num}, y: struct{Num,Num},
) Num {
    std.debug.assert(x[0] < x[1] and y[0] < y[1]);
    return @min(x[1],y[1]) - @max(x[0],y[0]);
}

/// Returns a vector measuring how much two rectangles intersect in each axis.
/// If either dimension is negative, it means there is no intersection. Asserts
/// that both rectangles have positive widths and heights
fn recIntersection(r1: rl.Rectangle, r2: rl.Rectangle) rl.Vector2 {
    std.debug.assert(@min(r1.width, r1.height, r2.width, r2.height) > 0.0);
    return .{
        .x = intersection(f32, .{r1.x, r1.x+r1.width}, .{r2.x, r2.x+r2.width}),
        .y = intersection(f32, .{r1.y, r1.y+r1.height}, .{r2.y, r2.y+r2.height}),
    };
}

pub fn fixCollisionRecs(r1: *rl.Rectangle, r2: rl.Rectangle) void {
    const depth = recIntersection(r1.*,r2);
    std.debug.assert(@min(depth.x, depth.y) > 0.0);
    if (depth.x < depth.y) {
        const diff = r2.x - r1.x;
        var sign = std.math.sign(diff);
        if (sign == 0) sign = 1;
        r1.x -= sign * @abs(depth.x);
    } else {
        const diff = r2.y - r1.y;
        var sign = std.math.sign(diff);
        if (sign == 0) sign = 1;
        r1.y -= sign * @abs(depth.y);
    }
}

pub fn collisionDepthAxis(xs: []rl.Vector2, ys: []rl.Vector2,
    axis: rl.Vector2
) f32 {
    const dot = .{xs[0].dotProduct(axis), ys[0].dotProduct(axis)};
    var x = .{.min = dot[0], .max = dot[0]};
    var y = .{.min = dot[1], .max = dot[1]};
    for (0..@max(xs.len,ys.len)) |i| {
        if (i<xs.len) {
            if (xs[i] < x.min) x.min = xs[i]
            else if (xs[i] > x.max) x.max = xs[i];
        }
        if (i<ys.len) {
            if (ys[i] < y.min) y.min = ys[i]
            else if (ys[i] > y.max) y.max = ys[i];
        }
    }
    return intersection(f32,.{x.min,x.max},.{y.min,y.max});
}

/// Finds the axis with least collision depth in `axes`, stores it to `minAxis`
/// and returns the depth. Negative depth means the stored `minAxis` is a
/// separating axis, and the polygons aren't colliding. May not be sufficient
/// for accurate collision checking if not enough `axes` are provided or either
/// `xs` or `ys` are non-convex.
pub fn minCollisionDepthAxes(xs: []rl.Vector2, ys: []rl.Vector2,
    axes: []rl.Vector2, minAxis: *rl.Vector2
) f32 {
    std.debug.assert(xs.len*ys.len*axes.len != 0); // no empty arrays
    var minDepth = std.math.floatMax(f32);
    for (axes) |axis| {
        std.debug.assert(@abs(axis.length()-1.0) < 1e-5);
        const depth = collisionDepthAxis(xs, ys, axis);
        if (depth < minDepth) {
            minDepth = depth;
            minAxis.* = axis;
        }
        if (depth < 0.0)
            return depth;
    }
    return minDepth;
}

/// Loads the file in `path` into the provided buffer. Asserts that
/// `buf` is at least big enough to store the full file.
pub fn loadFileStatic(path: []const u8, buf: []u8, nullTerminator: bool) !void {
    const file = try std.fs.cwd().openFile(path, .{.mode=.read_only});
    defer file.close();
    const eof = try file.getEndPos();
    std.debug.assert(buf.len >= if (!nullTerminator) eof else eof + 1
        // buffer should be able to hold at least as many bytes as the file size
    );
    _ = try file.read(buf[0..eof]);
    if (nullTerminator) {
        buf[eof] = 0;
    }
}

pub inline fn sliceCast(Target: type, slice: anytype) []Target {
    const Source = comptime blk: {
        const Slice = @TypeOf(slice);
        const info = @typeInfo(Slice);
        if (info.pointer.size != .slice) @compileError(@typeName(Slice)
            ++ " is not a slice type\n");
        break :blk info.pointer.child;
    };

    std.debug.assert((slice.len * @sizeOf(Source)) % @sizeOf(Target) == 0);
    const len = (slice.len * @sizeOf(Source)) / @sizeOf(Target);
    return @as([*]Target, @ptrCast(@alignCast(slice.ptr)))[0..len];
}

/// Returns a heap-allocated buffer with the contents of the file. Delegates
/// deallocation responsibility to the caller
pub fn loadFileDynamic(gpa: std.mem.Allocator, path: []const u8,
    nullTerminator: bool, comptime AlignAs: ?type
) ![]align(if (AlignAs) |T| @alignOf(T) else 1) u8 {
    const file = try std.fs.cwd().openFile(path, .{.mode=.read_only});
    defer file.close();
    const sz = (try file.getEndPos()) + @as(u64,if (nullTerminator) 1 else 0);
    std.debug.print("file size: {d}\n", .{sz});
    const buf = try gpa.alignedAlloc(u8, .of(AlignAs orelse u8), sz);
    errdefer gpa.free(buf);
    _ = try file.read(buf);
    if (nullTerminator) {
        buf[sz-1] = 0;
    }
    return buf;
}

pub fn saveRectsToFile(path: []const u8, recs: []rl.Rectangle) !void {
    const file = try std.fs.cwd().createFile(path, .{});
    defer file.close();
    _ = try file.write(@as([*]u8, @ptrCast(recs.ptr))[0..recs.len*@sizeOf(rl.Rectangle)]);
}

pub fn loadRectsFromFile(path: []const u8, gpa: std.mem.Allocator,
    recs: *std.ArrayList(rl.Rectangle)
) !void {
    const dir = std.fs.cwd();
    const file = dir.openFile(path, .{ .mode = .read_only })
        catch try dir.createFile(path, .{.read = true});
    defer file.close();

    // if ran in debug mode, the map may be loaded from a different directory,
    // these lines are for knowing the current working directory in such
    // circumstances:
    // var pathbuf: [0x80]u8 = undefined;
    // const fullpath = try dir.realpath(path, &pathbuf);
    // std.debug.print("{s}\n", .{fullpath});

    const stride: usize = @sizeOf([4]f32);
    comptime std.debug.assert(@sizeOf(rl.Rectangle) == stride);

    const eof: usize = try file.getEndPos();
    var recb: [stride]u8 = undefined;
    if (eof < stride) return;
    var i: usize = 0;
    while (i < eof) : (i += stride) {
        _ = try file.read(&recb);
        try recs.append(gpa, @bitCast(recb));
        try file.seekTo(i);
    }
}

pub fn minMax(x: anytype, y: anytype) struct{@TypeOf(x), @TypeOf(x)} {
    return if (x < y) .{x,y} else .{y,x};
}
