/// Drawing program
///
/// TODO: implement undo:
///       - divide the draw texture with a grid of cells
///       - when a mouse button is down, record every cell affected by change 
///         like it was before mouse button is released
///       - push them on the stack
///       - the stack also has a index of where to rollback to
///       - cells are a rectangle image and the grid indices of where to
///         restore it

const std = @import("std");
const print = std.debug.print;

const rl = @import("raylib");
const rg = @import("raygui");

const TARGET_FPS = 120;

const screenWidth = 1920;
const screenHeight = 1080;

const bottom_offset = (screenHeight * 5) / 100;
const left_offset = (screenWidth * 5) / 100;
const tool_zone = rl.Rectangle {
    .x = 0,
    .y = 0,
    .width = left_offset,
    .height = screenHeight - bottom_offset,
};
const color_zone = rl.Rectangle {
    .x = 0,
    .y = screenHeight - bottom_offset,
    .width = screenWidth,
    .height = bottom_offset,
};
const fps_coord = rl.Vector2{ 
    .x = color_zone.x + color_zone.width - 100,
    .y = color_zone.y + color_zone.height - 20,
};
const draw_zone = rl.Rectangle {
    .x = left_offset,
    .y = 0,
    .width = screenWidth - left_offset,
    .height = screenHeight - bottom_offset,
};

var color_palette = [_]rl.Color{
    .black,
    .white,
    .light_gray,
    .gray,
    .dark_gray,
    .gold,
    .pink,
    .red,
    .maroon,
    .green,
    .lime,
    .dark_green,
    .sky_blue,
    .blue,
    .dark_blue,
    .purple,
    .violet,
    .dark_purple,
    .beige,
    .brown,
    .dark_brown,
    .yellow,
};
const NUM_COLORS = color_palette.len;

// size of the side of the square of a color
const color_palette_box_side = color_zone.height * 0.9 * 0.5;
const color_palette_recs = init_recs: {
    var recs: [NUM_COLORS]rl.Rectangle = undefined;
    // for brievety
    const c = color_palette_box_side;
    // horizontal spacing between boxes
    const dx = @ceil(c * 0.07);
    // vertical spacing between boxes
    const dy = c * 0.1;
    // starting x coord
    const x0 = color_zone.x + dx;
    // starting y coord
    const y0 = color_zone.y + dy;
    // number of colors in a row
    const n = NUM_COLORS >> 1;

    for (&recs, 0..) |*rec, i| {
        const row = @as(comptime_float, @floatFromInt(i % n));
        const col = @as(comptime_float, @floatFromInt(i / n));
        rec.x = x0 + c * row + dx * row;
        rec.y = y0 + c * col + dy * col;
        rec.width = c;
        rec.height = c;
    }
    break :init_recs recs;
};

const HSV_NUM = 3;
const hsv_slider_recs = init_recs: {
    var recs: [HSV_NUM]rl.Rectangle = undefined;
    const lastrec = color_palette_recs[color_palette_recs.len - 1];
    const x0 = lastrec.x + color_palette_box_side * 4;
    const y0 = lastrec.y - color_palette_box_side;
    const w = color_palette_box_side * 8;
    const h = color_palette_box_side * 0.5;
    for (0..HSV_NUM) |i| {
        recs[i].x = x0 + i * w;
        recs[i].y = y0;
        recs[i].width = w;
        recs[i].height = h;
    }
    break: init_recs recs;
};
const hsv_label_recs = init_recs: {
    var recs: [HSV_NUM]rl.Rectangle = undefined;
    for (hsv_slider_recs, 0..) |r, i| {
        recs[i].x = r.x;
        recs[i].y = r.y + r.height;
        recs[i].width = r.width;
        recs[i].height = r.height * 2;
    }
    break: init_recs recs;
};

const undo_preview_prev = init: {
    const last_slider = hsv_slider_recs[HSV_NUM - 1];
    break: init rl.Rectangle{
        .x = last_slider.x + last_slider.width + 10,
        .y = last_slider.y,
        .width = 50,
        .height = color_zone.height * 0.8,
    };
};

const undo_preview = rl.Rectangle{
    .x = undo_preview_prev.x + undo_preview_prev.width + 10,
    .y = undo_preview_prev.y,
    .width = 200,
    .height = undo_preview_prev.width,
};

const undo_preview_next = rl.Rectangle{
    .x = undo_preview.x + undo_preview.width + 10,
    .y = undo_preview_prev.y,
    .width = undo_preview_prev.width,
    .height = undo_preview_prev.width,
};

const Tool = enum (u8) {
    pen,
    line,
    rectangle,
    circle,
};

const ShapeSubTool = enum {
    full,
    outline,
    both,
};

const tool_select_recs = init_recs: {
    const tools_num = @typeInfo(Tool).@"enum".field_values.len;
    var recs: [tools_num]rl.Rectangle = undefined;
    const cx = tool_zone.width * 0.9;
    const cy = cx * 0.35;
    const dx = cx * 0.1 * 0.5;
    const dy = dx * 0.5;
    const x0 = tool_zone.x + dx;
    const y0 = tool_zone.y + dy;
    for (&recs, 0..) |*r, i| {
        r.x = x0;
        r.y = y0 + cy * i + dy * i;
        r.width = cx;
        r.height = cy;
    }
    break :init_recs recs;
};

const toolbox_margin = tool_zone.width * 0.045;
const subtool_select_recs = init_recs: {
    const subtools_num = @typeInfo(ShapeSubTool).@"enum".field_values.len;    
    var recs: [subtools_num]rl.Rectangle = undefined;
    const last_tool_rec = tool_select_recs[tool_select_recs.len - 1];
    const cx = tool_zone.width * 0.9;
    const cy = cx * 0.35;
    const dx = cx * 0.1 * 0.5;
    const dy = dx * 0.5;
    const x0 = tool_zone.x + dx;
    const y0 = tool_zone.y + dy + last_tool_rec.y + last_tool_rec.height + 5 * toolbox_margin;
    for (0..subtools_num) |i| {
        const tmp = @as(f32, @floatFromInt(i));
        recs[i] = .{
            .x = x0,
            .y = y0 + cy * tmp + dy * tmp,
            .width = cx,
            .height = cy,
        };
    }
    break: init_recs recs;
};

// types for our undo recording
const UndoFrame = rl.Image;
const UndoDeque = std.Deque(UndoFrame);
const UNDO_INITIAL_CAP = 16;

// global variables
var primary_color: usize = 0;
var secondary_color: usize = 0;
var last_clicked_color: usize = 0;
var hsv_arr = [HSV_NUM]f32{ 0, 0, 0 };
var canvas: rl.RenderTexture = undefined;
var preview_canvas: rl.RenderTexture = undefined;
var selected_tool: Tool = .pen;
var selected_shape_sub_tool: ShapeSubTool = .full;
var g_thickness: f32 = 1.0;
//var camera: rl.Camera2D = .{
//    .offset = .{ .x = 0, .y = 0 },
//    //.target = .{ .x = draw_zone.x + draw_zone.width * 0.5, .y = draw_zone.y + draw_zone.height * 0.5 },
//    .target = .{ .x = 0, .y = 0 },
//    .rotation = 0,
//    .zoom = 1,
//};
var undo_dq: UndoDeque = undefined;
var allocator: std.mem.Allocator = undefined;
var undo_preview_idx: usize = 0;
var undo_preview_updated: bool = true;
var undo_preview_canvas: rl.RenderTexture = undefined;

pub fn main() anyerror!void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    allocator = arena.allocator();
    undo_dq = try UndoDeque.initCapacity(allocator, UNDO_INITIAL_CAP);
    defer undo_dq.deinit(allocator);

    rl.initWindow(screenWidth, screenHeight, "Dessin");
    defer rl.closeWindow(); // Close window and OpenGL context

    rl.setTargetFPS(TARGET_FPS);

    canvas = try rl.loadRenderTexture(draw_zone.width, draw_zone.height);
    preview_canvas = try rl.loadRenderTexture(draw_zone.width, draw_zone.height);
    undo_preview_canvas = try rl.loadRenderTexture(undo_preview.width, undo_preview.height);
    rl.beginTextureMode(canvas);
    rl.clearBackground(.white);
    rl.endTextureMode();

    // Main game loop
    while (!rl.windowShouldClose()) { // Detect window close button or ESC key
        // Update
        const mouse_pos = rl.getMousePosition();

        if (rl.isKeyDown(.left_control) and rl.isKeyPressed(.z)) {
            undo();
        }

        if (rl.checkCollisionPointRec(mouse_pos, draw_zone)) {
            // TODO: if the last mouse_pos was within bounds, finish the state
            // if the mouse button is held down still
            update_draw_zone(mouse_pos);
        } else if (rl.checkCollisionPointRec(mouse_pos, tool_zone)) {
            update_tool_zone(mouse_pos);
        } else if (rl.checkCollisionPointRec(mouse_pos, color_zone)) {
            update_color_zone(mouse_pos);
        }

        // Draw
        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(.white);
        drawBorders();

        draw_draw_zone();
        draw_tool_zone();
        draw_color_zone();
    }
}

fn update_draw_zone(mouse_pos: rl.Vector2) void {
    rl.setMouseCursor(.crosshair);
    const mouse_pos_rel = rl.math.vector2Subtract(mouse_pos, .{ .x = draw_zone.x, .y = draw_zone.y });

    // clear preview canvas
    rl.beginTextureMode(preview_canvas);
    rl.clearBackground(.blank);
    rl.endTextureMode();

    //const renderScale = rl.Vector2 {
    //    .x = @as(f32, @floatFromInt(rl.getRenderWidth())) /  @as(f32, @floatFromInt(rl.getScreenWidth())),
    //    .y = @as(f32, @floatFromInt(rl.getRenderHeight())) / @as(f32, @floatFromInt(rl.getScreenHeight())),
    //};

    // Translate based on mouse right click
    //if (rl.isKeyDown(.left_control)) {
    //    if (rl.isMouseButtonDown(.left)) {
    //        print("translate\n", .{});
    //        const delta = rl.math.vector2Scale(rl.getMouseDelta(), -1.0 / camera.zoom);
    //        camera.target = rl.math.vector2Add(camera.target, delta);
    //    }
    //    const wheel = rl.getMouseWheelMove();
    //    if (wheel != 0) {
    //        print("zoom {}\n", .{ wheel });
    //        // Zoom based on mouse wheel
    //        // Get the world point that is under the mouse
    //        const mouseWorldPos = rl.getScreenToWorld2D(mouse_pos, camera);

    //        // Set the offset to where the mouse is, mouse is scaled to viewport space, but offset is in unscaled pixels
    //        camera.offset = rl.math.vector2Multiply(mouse_pos, renderScale);

    //        // Set the target to match, so that the camera maps the world space point
    //        // under the cursor to the screen space point under the cursor at any zoom
    //        camera.target = mouseWorldPos;

    //        // Zoom increment
    //        // Uses log scaling to provide consistent zoom speed
    //        const scale = 0.2 * wheel;
    //        camera.zoom = rl.math.clamp(std.math.exp(std.math.log(f32, 10, camera.zoom)+scale), 0.125, 64.0);
    //    }
    //}

    //print("mouse {} target {} offset {}\n", .{ mouse_pos, camera.target, camera.offset });
    
    // on frame where mouse is pressed, not held, save the current texture as 
    // an image in the undo deque
    // TODO: this will not do for complex tools such as region manipulation
    // and pasting from clipboard
    if (rl.isMouseButtonPressed(.left) or rl.isMouseButtonPressed(.right)) {
        record_undo_frame();
    }

    const mwheel = rl.getMouseWheelMove();
    if (mwheel != 0) {
        g_thickness += mwheel;
    }

    switch (selected_tool) {
        .pen => update_draw_zone_pen(mouse_pos_rel),
        .line, .rectangle, .circle => update_draw_zone_preview_tool(mouse_pos_rel),
    }
}

fn update_tool_zone(mouse_pos: rl.Vector2) void {
    rl.setMouseCursor(.default);

    // find if a tool is selected
    const toolvalues = @typeInfo(Tool).@"enum".field_values;
    const toolsel = inline for (tool_select_recs, toolvalues) |r, x| {
        if (rl.checkCollisionPointRec(mouse_pos, r)) {
            break @as(Tool, @fromBackingInt(x));
        }
    } else selected_tool;
    // find if a subtool is selected
    const subtoolvalues = @typeInfo(ShapeSubTool).@"enum".field_values;
    const subtoolsel = inline for (subtool_select_recs, subtoolvalues) |r, x| {
        if (rl.checkCollisionPointRec(mouse_pos, r)) {
            break @as(ShapeSubTool, @fromBackingInt(x));
        }
    } else selected_shape_sub_tool;
    if (rl.isMouseButtonDown(.left)) {
        selected_tool = toolsel;
        selected_shape_sub_tool = subtoolsel;
    }
}

fn update_color_zone(mouse_pos: rl.Vector2) void {
    rl.setMouseCursor(.default);

    // find if a color is selected
    const color_idx = for (color_palette_recs, 0..) |r, i| {
        if (rl.checkCollisionPointRec(mouse_pos, r)) {
            break i;
        }
    } else NUM_COLORS;
    
    if (color_idx < NUM_COLORS) {
        if (rl.isMouseButtonDown(.left)) {
            primary_color = color_idx;
            update_hsv_slider(color_idx);
        } else if (rl.isMouseButtonDown(.right)) {
            secondary_color = color_idx;
            update_hsv_slider(color_idx);
        }
    }
}

fn update_hsv_slider(colidx: usize) void {
    last_clicked_color = colidx;
    const hsv = rl.colorToHSV(color_palette[last_clicked_color]);
    hsv_arr[0] = hsv.x;
    hsv_arr[1] = hsv.y;
    hsv_arr[2] = hsv.z;
}

fn draw_draw_zone() void {
    //print("draw zone canvas.texture.id={}\n", .{canvas.texture.id});
    rl.drawTextureRec(
        canvas.texture,
        .{ .x = 0, .y = 0, .width = @floatFromInt(canvas.texture.width), .height = @floatFromInt(-canvas.texture.height) },
        .{ .x = draw_zone.x, .y = draw_zone.y },
        .white
    );
    // draw preview canvas
    rl.drawTextureRec(
        preview_canvas.texture,
        .{ .x = 0, .y = 0, .width = @floatFromInt(canvas.texture.width), .height = @floatFromInt(-canvas.texture.height) },
        .{ .x = draw_zone.x, .y = draw_zone.y },
        .white
    );
}

fn draw_tool_zone() void {
    for (@typeInfo(Tool).@"enum".field_names, tool_select_recs) |name, r| {
        rl.drawRectangleLinesEx(r, 2, .black);
        rl.drawText(name, @intFromFloat(r.x + toolbox_margin), @intFromFloat(r.y + toolbox_margin), 14, .black);
    }

    // display sub tool menu for the selected tool
    switch (selected_tool) {
        .pen => draw_sub_tool_pen(),
        .line => draw_sub_tool_line(),
        .rectangle => draw_sub_tool_rectangle(),
        .circle => draw_sub_tool_circle(),
    }
}

fn draw_sub_tool_pen() void {
    // nothing for now
}

fn draw_sub_tool_line() void {
    // nothing for now
}

fn draw_sub_tool_rectangle() void {
	for (subtool_select_recs, @typeInfo(ShapeSubTool).@"enum".field_names) |r, name| {
        rl.drawRectangleLinesEx(r, 2, .black);
        rl.drawText(name, @intFromFloat(r.x + toolbox_margin), @intFromFloat(r.y + toolbox_margin), 14, .black);
    }
}

fn draw_sub_tool_circle() void {
    // same thing
    draw_sub_tool_rectangle();
}

fn draw_color_zone() void {
    for (color_palette, color_palette_recs) |c, r| {
        rl.drawRectangleRec(r, c);
        rl.drawRectangleLinesEx(r, 2, .black);
    }
    
    for (0..HSV_NUM, hsv_slider_recs, hsv_label_recs) |i, s, l| {
        const maxvalue: f32 = if (i == 0) 360 else 1;
        const ret = rg.sliderBar(s, null, null, &hsv_arr[i], 0, maxvalue);
        var buf: [32]u8 = undefined;
        const str = std.mem.printSentinel(&buf, "{}", .{hsv_arr[i]}, 0) catch "err";
        _ = rg.label(l, str);
        if (ret != 0) {
            // update last clicked color with new slider value
            color_palette[last_clicked_color] = rl.colorFromHSV(hsv_arr[0], hsv_arr[1], hsv_arr[2]);
        }
    }

    rl.drawFPS(fps_coord.x, fps_coord.y);

    // undo deque navigation preview
    if (rg.button(undo_preview_prev, "prev")) {
        decrement_undo_preview_idx();
    }
    if (rg.button(undo_preview_next, "next")) {
        increment_undo_preview_idx();
    }
    
    // display undo deque preview image at index
    if (undo_dq.len > 0 and undo_preview_updated) {
        var img = rl.imageCopy(undo_dq.at(undo_preview_idx));
        // TODO: try resizeNN if better
        rl.imageFlipVertical(&img);
        rl.imageResize(&img, undo_preview.width, undo_preview.height);
        rl.updateTexture(undo_preview_canvas.texture, img.data);
        rl.unloadImage(img);
        undo_preview_updated = false;
    }

    rl.drawTexture(
        undo_preview_canvas.texture, 
        @as(i32, @intFromFloat(undo_preview.x)),
        @as(i32, @intFromFloat(undo_preview.y)),
        .white,
    );
}

fn drawBorders() void {
    rl.drawRectangleRec(tool_zone, .light_gray);
    rl.drawLineEx(.{ .x = left_offset, .y = 0 }, .{ .x = left_offset, .y = color_zone.y }, 2.0, .black);
    rl.drawRectangleRec(color_zone, .light_gray);
    rl.drawLineEx(.{ .x = 0, .y = color_zone.y }, .{ .x = screenWidth, .y = color_zone.y }, 2.0, .black);
}

fn update_draw_zone_pen(mouse_pos: rl.Vector2) void {
    const mouse_delta = rl.getMouseDelta();
    const p0 = mouse_pos;
    const p1 = rl.math.vector2Subtract(mouse_pos, mouse_delta);

    rl.beginTextureMode(canvas);
    //rl.beginMode2D(camera);

    if (rl.isMouseButtonDown(.left)) {
        rl.drawLineEx(p0, p1, g_thickness, color_palette[primary_color]);
    } else if (rl.isMouseButtonDown(.right)) {
        rl.drawLineEx(p0, p1, g_thickness, color_palette[secondary_color]);
    }

    //rl.endMode2D();
    rl.endTextureMode();
}

fn update_draw_zone_preview_tool(mouse_pos: rl.Vector2) void {
    // locally scoped global state variable
    const S = struct {
        var state: enum {
            reset,
            preview,
        } = .reset;
        var start_pos: rl.Vector2 = .{ .x = 0, .y = 0 };
        var mousebutton: rl.MouseButton = undefined;
    };

    switch (S.state) {
        .reset => {
            if (rl.isMouseButtonPressed(.left)) {
                S.state = .preview;
                S.start_pos = mouse_pos;
                S.mousebutton = .left;
            } else if (rl.isMouseButtonPressed(.right)) {
                S.state = .preview;
                S.start_pos = mouse_pos;
                S.mousebutton = .right;
            }
        },
        .preview => {
            const col_idx = if (S.mousebutton == .left) primary_color else secondary_color;
            // draw on preview canvas if button is still held
            if (rl.isMouseButtonDown(S.mousebutton)) {
                tool_texture_draw(preview_canvas, S.start_pos, mouse_pos, g_thickness, col_idx);
            }

            // draw on real canvas on button release
            if (rl.isMouseButtonReleased(S.mousebutton)) {
                S.state = .reset;
                tool_texture_draw(canvas, S.start_pos, mouse_pos, g_thickness, col_idx);
            }

            // if the other mouse button is pressed, reset
            if ((S.mousebutton == .left and rl.isMouseButtonPressed(.right)) or (S.mousebutton == .right and rl.isMouseButtonPressed(.left))) {
                S.state = .reset;
            }
        },
    }
}

fn tool_texture_draw(tx: rl.RenderTexture, p0: rl.Vector2, p1: rl.Vector2, thickness: f32, color_idx: usize) void {
    rl.beginTextureMode(tx);
    //rl.beginMode2D(camera);

    switch (selected_tool) {
        .line => tool_line_draw(p0, p1, thickness, color_idx),
        .rectangle => tool_rectangle_draw(p0, p1, thickness, color_idx),
        .circle => tool_circle_draw(p0, p1, thickness, color_idx),
        else => unreachable,
    }

    //rl.endMode2D();
    rl.endTextureMode();
}

fn tool_line_draw(p0: rl.Vector2, p1: rl.Vector2, thickness: f32, color_idx: usize) void {
    rl.drawLineEx(p0, p1, thickness, color_palette[color_idx]);
}

fn tool_rectangle_draw(p0: rl.Vector2, p1: rl.Vector2, thickness: f32, color_idx: usize) void {
    var rec: rl.Rectangle = undefined;
    //rl.drawRectangleLinesEx(.{ .x = p0.x, .y = p0.y, .width = p1.x - p0.x, .height = p1.y - p0.y }, thickness, color_palette[color_idx]);
    if (p0.x > p1.x) {
        if (p0.y > p1.y) {
            rec = .{ .x = p1.x, .y = p1.y, .width = p0.x - p1.x, .height = p0.y - p1.y };
        } else {
            rec = .{ .x = p1.x, .y = p0.y, .width = p0.x - p1.x, .height = p1.y - p0.y };
        }
    } else {
        if (p0.y > p1.y) {
            rec = .{ .x = p0.x, .y = p1.y, .width = p1.x - p0.x, .height = p0.y - p1.y };
        } else {
            rec = .{ .x = p0.x, .y = p0.y, .width = p1.x - p0.x, .height = p1.y - p0.y };
        }
    }

    switch (selected_shape_sub_tool) {
        .full => rl.drawRectangleRec(rec, color_palette[color_idx]),
        .outline => rl.drawRectangleLinesEx(rec, thickness, color_palette[color_idx]),
        .both => {
            // outline is the opposite color of what is selected
            const outcol = if (color_idx == primary_color) secondary_color else primary_color;
            rl.drawRectangleRec(rec, color_palette[color_idx]);
            rl.drawRectangleLinesEx(rec, thickness, color_palette[outcol]);
        },
    }
}

fn tool_circle_draw(p0: rl.Vector2, p1: rl.Vector2, thickness: f32, color_idx: usize) void {
    const r = rl.math.vector2Length(rl.math.vector2Subtract(p1, p0));
    
    switch (selected_shape_sub_tool) {
        .full => rl.drawCircleV(p0, r, color_palette[color_idx]),
        .outline => rl.drawCircleLinesEx(p0, r, thickness, color_palette[color_idx]),
        .both => {
            // outline is the opposite color of what is selected
            const outcol = if (color_idx == primary_color) secondary_color else primary_color;
            rl.drawCircleV(p0, r, color_palette[color_idx]);
            rl.drawCircleLinesEx(p0, r, thickness, color_palette[outcol]);
        },
    }
}

fn record_undo_frame() void {
    print("recording undo frame\n", .{});
    const img = rl.loadImageFromTexture(canvas.texture) catch |err| {
        print("failed to load image from texture: {}\n", .{ err });
        return;
    };
    undo_dq.pushBack(allocator, img) catch {
        print("memory error\n", .{});
    };
    increment_undo_preview_idx();
    print("undo_dq head {} len {}\n", .{ undo_dq.head, undo_dq.len });
}
 
fn undo() void {
    print("undo\n", .{});
    if (undo_dq.popBack()) |frame| {
        rl.updateTexture(canvas.texture, frame.data);
        rl.unloadImage(frame);
        while (undo_preview_idx >= undo_dq.len) {
            decrement_undo_preview_idx();
        }
    }
}

fn decrement_undo_preview_idx() void {
    if (undo_preview_idx > 0) {
        undo_preview_idx -= 1;
        undo_preview_updated = true;
        print("decrement undo preview idx to {} len {}\n", .{ undo_preview_idx, undo_dq.len });
    }
}

fn increment_undo_preview_idx() void {
    if (undo_preview_idx + 1 < undo_dq.len) {
        undo_preview_idx += 1;
        undo_preview_updated = true;
        print("increment undo preview idx to {}, len {}\n", .{ undo_preview_idx, undo_dq.len });
    }
}
