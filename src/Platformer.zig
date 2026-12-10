const rlzig = @import("root.zig");
const rl = rlzig.rl;
const rgui = rlzig.rgui;
const rmath = rl.math;
const std = rlzig.std;
const Self = @This();
const HardwareInput = rlzig.HardwareInput;
const Seconds = f32;
const Player = rlzig.Player;

const PropMaterial = @import("Editor.zig").Material;

const Collision = struct {
    // material: PropMaterial,
    horizontal: bool,
    vertical: bool,
    onGround: bool,
};

const InputName = enum(u4) {
    up = 0,
    down,
    left,
    right,
    jump,
    duck,
};

const InputMap = struct {
    pub const Parent = rlzig.EnumMap(InputName, HardwareInput);
    parent: Parent,

    pub fn is(self: *@This(), state: HardwareInput.State, name: InputName) bool {
        return HardwareInput.is(self.parent.at(name), state);
    }
};

/// deprecated, any instance of this should be replaced by `input_map`
var inputMap = InputMap{ .parent = .new(&.{
    .{ .up, .{ .keyboard = .e } },
    .{ .down, .{ .keyboard = .d } },
    .{ .left, .{ .keyboard = .s } },
    .{ .right, .{ .keyboard = .f } },
    .{ .jump, .{ .keyboard = .space } },
    .{ .duck, .{ .keyboard = .z } },
}) };

var input_map: std.EnumMap(InputName, []const HardwareInput) = .init(.{
        .up = &.{.{.keyboard = .w}},
        .down = &.{.{.keyboard = .s}},
        .left = &.{.{.keyboard = .a}},
        .right = &.{.{.keyboard = .d}},
        .jump = &.{.{.keyboard = .space}, .{.keyboard = .j}},
        .duck = &.{.{.keyboard = .left_shift}, .{.keyboard = .k}},
});

fn inputMapQuery(state: HardwareInput.State, name: InputName) bool {
    for (input_map.getAssertContains(name)) |hardware_input|
        if (hardware_input.is(state)) return true;
    return false;
}

const Physics = struct {
    const Float = f32;
    // gravity: Float = 2000.0,
    // hAccel: Float = 2000.0,
    // maxHVel: Float = 400.0,
    // jumpImpulse: Float = 608,
    // minSpeedThreshold: Float = 1e-4,

    gravity: Float = 2000,
    hAccel: Float = 2000,
    hAccelBoost: Float = 3000,
    maxHVel: Float = 400,
    maxHVelBoost: Float = 900,
    jumpImpulse: Float = 608,
    jumpImpulseBoost: Float = 800,
    minSpeedThreshold: Float = 1e-4,
};

const Flags = enum {
    opposing_horizontal_speed,
    active_impulse,
};

var physics: Physics = undefined;

gpa: std.mem.Allocator,
map: []rl.Rectangle,
prop_materials: []PropMaterial,
player: Player,
prev_vel: rl.Vector2,
camera: rl.Camera2D,
deadzone: rl.Rectangle,
rmd: rl.Vector2,
collision: Collision,
print_buffer: []u8,
input_held_time: [InputMap.Parent.count]Seconds,
// moving_opposite_h: bool = false,
flags: std.EnumSet(Flags),
moving_opposite_t: Seconds = 0.0,
init_drag_vel: rl.Vector2 = .{ .x = 0, .y = 0 },

pub fn init(self: *Self, gpa: std.mem.Allocator, map: []rl.Rectangle,
    materials: []PropMaterial, print_buffer: []u8
) !void {
    self.gpa = gpa;
    // const buf = try self.gpa.alloc(u8, 32);
    // self.gpa.free(buf);
    const buf = try rlzig.loadFileDynamic(self.gpa, "physics.zon", true, null);
    defer self.gpa.free(buf);
    physics = try std.zon.parse.fromSlice(Physics, self.gpa, buf[0 .. buf.len - 1 :0], null, .{});

    self.input_held_time = .{0.0} ** InputMap.Parent.count;
    self.flags = .initEmpty();
    self.map = map;
    self.prop_materials = materials;
    self.print_buffer = print_buffer;
    self.rmd = .{ .x = 0, .y = 0 };
    self.collision = .{ .horizontal = false, .vertical = false, .onGround = false };
    self.player = .{
        .x = 0,
        .y = 0,
        .size = .{ .x = 32, .y = 64 },
        .vel = .{ .x = 0, .y = 0 },
        .orientation = .vertical,
    };
    std.debug.assert(self.player.x <= self.player.y);
    self.deadzone = .{ .x = -200, .y = -200, .width = 400, .height = 400 };
    self.camera = .{
        .target = .{ .x = 0, .y = 0 },
        .offset = rlzig.screenV().scale(0.5),
        .rotation = 0.0,
        .zoom = 1.0,
    };
    self.camFollow(0.3);
}

pub fn deinit(self: *Self) void {
    _ = self;
}

fn increaseHoldTime(self: *Self, input: InputName, time: Seconds) void {
    self.input_held_time[@intFromEnum(input)] += time;
}

pub fn update(self: *Self, delta: Seconds) !void {
    if (rgui.button(.{ .x = 30, .y = 400, .width = 300, .height = 50 },
                    "Update physics parameters")) {
        const buf = try rlzig.loadFileDynamic(self.gpa, "physics.zon", true,
                                              null);
        defer self.gpa.free(buf);
        physics = try std.zon.parse.fromSlice(Physics, self.gpa,
            buf[0 .. buf.len - 1 :0], null, .{});
    }

    var hmove = true;
    if (inputMapQuery(.down, .right)) {
        self.player.vel.x += physics.hAccel * delta;
        // self.moving_opposite_h = self.player.vel.x < 0.0;
        if (self.player.vel.x < 0.0) self.flags.insert(
            .opposing_horizontal_speed)
        else {
            // if (self.flags.contains(.active_impulse) and
            //     !self.collision.onGround and
            //     @abs(self.player.vel.x) > physics.maxHVel
            // )
            //    self.player.vel.x -= physics.hAccel * delta;
            self.flags.remove(.opposing_horizontal_speed);
        }
        // self.flags = .init(.{.opposing_horizontal_speed = self.player.vel.x
        //     < 0.0});
    } else if (inputMapQuery(.down, .left)) {
        self.player.vel.x -= physics.hAccel * delta;
        if (self.player.vel.x > 0.0) self.flags.insert(
            .opposing_horizontal_speed)
        else {
            // if (self.flags.contains(.active_impulse) and
            //     !self.collision.onGround and
            //     @abs(self.player.vel.x) > physics.maxHVel
            // )
            //    self.player.vel.x += physics.hAccel * delta;
            self.flags.remove(.opposing_horizontal_speed);
        }
        // self.flags = .init(.{.opposing_horizontal_speed = self.player.vel.x
        //     > 0.0});
    } else hmove = false;

    if (inputMapQuery(.released, .duck) and self.player.orientation == .horizontal) {
        self.player.orientation = .vertical;
        const isColliding = rl.checkCollisionRecs;
        const initPos = self.player.pos();
        var steps: u32 = 0;
        const maxSteps: u32 = @intFromFloat(self.player.maxFixShiftLength());

        var collisionFound = false;
        for (self.map) |rec| blk: {
            while (isColliding(self.player.rectangle(), rec)) {
                collisionFound = true;
                self.player.y -= 1;
                steps += 1;
                if (steps > maxSteps) break :blk;
            }
        }

        var index: usize = 0;
        const collmany = collidingMany(self.player.rectangle(), self.map,
            &index);
        _ = collmany;

        if (collidingMany(self.player.rectangle(), self.map, &index)) {
            self.player.x = initPos.x;
            self.player.y = initPos.y;
            self.player.orientation = .horizontal;
        } else self.player.orientation = .vertical;
    }

    if (inputMapQuery(.pressed, .duck) and self.player.orientation == .vertical) {
        self.player.orientation = .horizontal;
        var shifted = false;
        const w: f32, const h: f32 = .{ self.player.size.x,
            self.player.size.y };

        if (self.collision.onGround) {
            self.player.y += (h - w) / 2.0;
            shifted = true;
        }

        var index: usize = 0;
        if (collidingMany(self.player.rectangle(), self.map, &index)) {
            self.player.orientation = .vertical;
            if (shifted) self.player.y -= (h - w) / 2.0;
        }
    }

    if (inputMapQuery(.pressed, .jump) and self.collision.onGround) {
        if (!self.flags.contains(.active_impulse))
            self.player.vel.y = -physics.jumpImpulse
        else
            self.player.vel.y = -physics.jumpImpulseBoost;
    }

    if (!self.flags.contains(.active_impulse)) {
        self.player.vel.x = rmath.clamp(self.player.vel.x, -physics.maxHVel,
            physics.maxHVel);
    } else {
        self.player.vel.x = rmath.clamp(self.player.vel.x,
            -physics.maxHVelBoost, physics.maxHVelBoost);
    }

    self.prev_vel = self.player.vel;
    self.rmd = self.rmd.add(self.player.vel.scale(delta));

    // move the player
    {
        const vel = @Vector(2, i32){
            @intFromFloat(std.math.sign(self.rmd.x) *
                @floor(@abs(self.rmd.x))),
            @intFromFloat(std.math.sign(self.rmd.y) *
                @floor(@abs(self.rmd.y))),
        };
        self.rmd.x -= @floatFromInt(vel[0]);
        self.rmd.y -= @floatFromInt(vel[1]);

        var collision_index = move(Player, rl.Rectangle, self.map, vel,
            &self.collision, &self.player);

        self.collision.onGround = blk: {
            if (self.player.vel.y > 0) {
                break :blk self.collision.vertical;
            }

            if (self.player.vel.y < 0)
                break :blk false;

            // here, the vertical velocity must be zero, meaning there was
            // no vertical motion this frame, and thus,
            // `self.collision.vertical` should be false at this point.
            std.debug.assert(!self.collision.vertical);

            // this branch should be reached when the player has been
            // on ground for more than one frame. the task now is to determine
            // whether there is still valid ground below, updating the vertical
            // collision accordingly, and if not, allowing code below to apply
            // gravity.
            var aabb = self.player.rectangle();
            aabb.height += 1;
            for (self.map, 0..) |prop, i| if (rl.checkCollisionRecs(prop,
                aabb)
            ) {
                //_ = i;
                // if the motion code works as expected, the original bounding
                // box should NOT be colliding with anything
                std.debug.assert(!rl.checkCollisionRecs(prop,
                    self.player.rectangle()));
                self.collision.vertical = true;
                collision_index = i;
                break :blk true;
            };

            break :blk false;
        };

        if (self.collision.vertical or self.collision.horizontal) {
            const collision_material = self.prop_materials[collision_index];
            // const colliding_prop = self.map[collision_index];

            // determine collision response
            switch (collision_material) {
                .normal => {
                    if (self.collision.vertical) {
                        self.player.vel.y = 0;
                    }
                    if (self.collision.horizontal) {
                        self.player.vel.x = 0;
                    }
                },
                .impulse => {
                    if (self.collision.vertical) {
                        self.player.vel.y = 0;
                    }
                    if (self.collision.horizontal) {
                        self.player.vel.x = 0;
                    }
                    self.flags.insert(.active_impulse);
                },
                .bounce => {
                    if (self.collision.vertical) {
                        self.player.vel.y *= -1;
                    }
                    if (self.collision.horizontal) {
                        self.player.vel.x *= -1;
                    }
                },
                .sticky => {},
            }

            if (collision_material == .normal)
                self.flags.remove(.active_impulse);
        }

        if (!self.collision.vertical)
            self.player.vel.y += physics.gravity * delta;
    }

    if ((self.flags.contains(.opposing_horizontal_speed) or !hmove) and
        self.collision.onGround
    ) blk: {
        self.moving_opposite_t += delta;
        if (@abs(self.player.vel.x) < physics.minSpeedThreshold) {
            self.player.vel.x = 0.0;
            break :blk;
        }
        self.player.vel.x = self.init_drag_vel.x * std.math.pow(f32, 0.12,
            self.moving_opposite_t * 12.0);
    } else {
        self.moving_opposite_t = 0.0;
        self.init_drag_vel.x = self.player.vel.x;
    }

    // self.camera.target =  self.player.pos().add(self.player.size.scale(0.5)).
    //     subtract(rlzig.screenV().scale(0.5));
    self.camFollow(delta);
}

pub fn draw(self: Self) void {
    rl.drawFPS(30,60);
    rl.beginMode2D(self.camera);
    //rl.drawRectangleLinesEx(self.deadzone, 4.0, .red);
    for (self.map, 0..) |rec, i| rl.drawRectangleRec(rec,
        PropMaterial.color_map.get(self.prop_materials[i]).?);
    self.player.draw();
    rl.endMode2D();
    const printed = std.fmt.bufPrint(self.print_buffer, "on ground: {s}\x00", .{if (self.collision.onGround) "true" else "false"}) catch unreachable;
    std.debug.assert(printed[printed.len - 1] == 0);
    rl.drawText(printed[0 .. printed.len - 1 :0], 30, 30, 21, .white);
    rlzig.drawVecCentered(3.0, .light_gray, self.player.vel.scale(1.0 / 10.0));
}

pub fn camFollow(self: *Self, delta: Seconds) void {
    rlzig.DeadzoneCamera2D.follow(.{
            .cam = &self.camera,
            .deadzone = &self.deadzone
        }, self.player.center(), delta
    );
}

/// Moves `obj` in integer steps along two axes, if collisions are found,
/// they're stored in `collision`, and `obj` steps back to the last
/// non-colliding position.
fn move(Movable: type, Solid: type, map: []Solid, vel: @Vector(2, i32),
    collision: *Collision, obj: *Movable
) usize {
    //std.debug.assert(!collidingMany(obj, map));
    const h_index = moveX(map, &collision.horizontal, obj, vel[0]);
    const v_index = moveY(map, &collision.vertical, obj, vel[1]);

    // if no collisions are found, v_index (which is expected to be 0) will
    // be returned. It can still be determined that no collision was found
    // anyway, since `collision` is an out-parameter.
    return if (collision.horizontal) h_index else v_index;
}

fn moveX(map: anytype, collision: *bool, obj: anytype, vel: i32) usize {
    return moveAxis(map, obj, collision, vel, &obj.x);
}

fn moveY(map: anytype, collision: *bool, obj: anytype, vel: i32) usize {
    return moveAxis(map, obj, collision, vel, &obj.y);
}

/// Moves `obj` along `axis` in `vel` steps, or one step before
/// collision. `axis` is intended to be a member of `obj`, since I don't
/// know any way of ensuring this, this is juts a blueprint that implements
/// `moveX` and `moveY`.
fn moveAxis(map: anytype, obj: anytype, collision: *bool, vel: i32, axis: *f32
) usize {
    const step: f16 = @floatFromInt(std.math.sign(vel));
    const steps: usize = @abs(vel);
    for (0..steps) |i| {
        axis.* += step;
        _ = i;
        // probably expensive in the long run, some form of broad-phase
        // collision detection may be necessary eventually.
        var index: usize = 0;
        if (collidingMany(obj, map, &index)) {
            axis.* -= step;
            collision.* = true;
            return index;
        }
    }
    collision.* = false;
    return 0;
}

fn recCenter(r: rl.Rectangle) rl.Vector2 {
    return .{ .x = r.x + r.width / 2.0, .y = r.y + r.height / 2.0 };
}

fn fastMove(map: []rl.Rectangle, player: *Player, vel: rl.Vector2) Collision {
    player.x += vel.x;
    player.y += vel.y;
    var out: Collision = .{ .horizontal = false, .vertical = false, .onGround = false };
    for (map) |rec| if (rl.checkCollisionRecs(rec, player.rectangle())) {
        const prec = player.rectangle();
        const xint = rlzig.intersection(f32, .{ rec.x, rec.x + rec.width }, .{ prec.x, prec.x + prec.width });
        const yint = rlzig.intersection(f32, .{ rec.y, rec.y + rec.height }, .{ prec.y, prec.y + prec.height });
        std.debug.assert(xint > 0.0 and yint > 0.0); // maybe >= ?
        std.debug.assert(@min(xint, yint) + @max(xint, yint) == xint + yint);
        if (@min(xint, yint) == xint) {
            out.horizontal = true;
            var sign: f32 = std.math.sign(vel.x);
            if (sign == 0.0) sign = 1.0;
            player.x -= sign * xint;
        } else {
            out.vertical = true;
            var sign: f32 = std.math.sign(vel.y);
            if (sign == 0.0) sign = 1.0;
            player.y -= sign * yint;
        }

        // var vec = recCenter(rec).subtract(recCenter(prec)).normalize();
        // vec.x *= xint;

    };
    return out;
}

fn collidingMany(movable: anytype, solids: anytype, index: *usize) bool {
    for (solids, 0..) |solid, i| if (colliding(movable, solid)) {
        index.* = i;
        return true;
    };
    return false;
}

fn willCollideWith(a: rl.Rectangle, b: rl.Rectangle, v: rl.Vector2) bool {
    const xs, const ys = .{ rlzig.recPoints(a), rlzig.recPoints(b) };
    const vP = (rl.Vector2{ .x = -v.y, .y = v.x }).normalize();
    return rlzig.checkCollisionAxes(&xs, &ys, &.{ vP, .{ .x = 1, .y = 0 }, .{ .x = 0, .y = 1 } });
}

/// Given rectangles `a` and `b`, if `a` moves along `v` in 1 unit of time
/// returns the time it takes for `a` to touch `b`
fn maxNonCollidingMotion(a: rl.Rectangle, b: rl.Rectangle, v: rl.Vector2
) rl.Vector2 {
    std.debug.assert(willCollideWith(a, b, v));
    const axm, const axM = .{ a.x, a.x + a.width };
    const aym, const ayM = .{ a.y, a.y + a.height };
    const bxm, const bxM = .{ b.x, b.x + b.width };
    const bym, const byM = .{ b.y, b.y + b.height };
    // am_i + t*v_i = bM_i
    // t = (bM_i - am_i)/v_i
    var tx = (bxM - axm) / v.x;
    std.debug.assert(tx <= 1.0);
    if (tx < 0.0)
        tx = (bxm - axM) / v.x;

    var ty = (byM - aym) / v.y;
    std.debug.assert(ty <= 1.0);
    if (ty < 0.0)
        ty = (bym - ayM) / v.y;

    return v.scale(@max(tx, ty));
}

fn colliding(movable: anytype, solid: anytype) bool {
    const T = comptime @TypeOf(movable);
    const U = comptime @TypeOf(solid);
    if (T == rl.Rectangle and U == rl.Rectangle) {
        return rl.checkCollisionRecs(movable, solid);
    } else if (T == *Player or T == *const Player and U == rl.Rectangle) {
        return rl.checkCollisionRecs(@as(*const Player, movable).rectangle(), solid);
    } else if (T == Player and U == rl.Rectangle) {
        return rl.checkCollisionRecs(@as(Player, movable).rectangle(), solid);
    } else @compileError("collision checking between " ++ @typeName(T) ++ " and " ++ @typeName(U) ++ " is not defined");
}
