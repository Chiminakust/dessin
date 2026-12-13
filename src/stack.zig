/// Simple generic stack implementation

const std = @import("std");
const Allocator = std.mem.Allocator;
const testing = std.testing;

pub const StackError = error {
    OutOfMemory,
    Empty,
};

pub fn Stack(comptime T: type) type {
    return struct {
        const Self = @This();

        /// Contents of the list. This field is intended to be accessed
        /// directly.
        ///
        /// Pointers to elements in this slice are invalidated by various
        /// functions of this ArrayList in accordance with the respective
        /// documentation.
        ///  An invalidated pointer may point either to valid or freed memory.
        items: []T,
        /// Stack pointer
        head: usize,
        
        /// Initialize with capacity to hold exactly `num` elements.
        /// Deinitialize with `deinit` or `toOwnedSlice`.
        pub fn initCapacity(gpa: Allocator, num: usize) Allocator.Error!Self {
            var self: Self = undefined;
            self.head = 0;
            self.items = try gpa.alloc(T, num);
            return self;
        }

        /// Release all allocated memory.
        pub fn deinit(self: *Self, gpa: Allocator) void {
            gpa.free(self.items);
            self.* = undefined;
        }

        /// Push an item on the top of the stack.
        pub fn push(self: *Self, item: T) StackError!void {
            if (self.head + 1 >= self.items.len) {
                // need to realloc
                return StackError.OutOfMemory;
            }
            self.items[self.head] = item;
            self.head += 1;
        }

        /// Pop an item from the top of the stack.
        pub fn pop(self: *Self) !T {
            if (self.head == 0) {
                return StackError.Empty;
            }
            self.head -= 1;
            return self.items[self.head];
        }
    };
}

test "init" {
    var s = try Stack(i32).initCapacity(testing.allocator, 32);
    defer s.deinit(testing.allocator);

    try testing.expect(s.items.len == 32);
    try testing.expect(s.head == 0);
}

test "push when empty" {
    var s = try Stack(i32).initCapacity(testing.allocator, 32);
    defer s.deinit(testing.allocator);
    
    try s.push(1);
    try testing.expect(s.items.len == 32);
    try testing.expect(s.head == 1);
    try testing.expect(s.items[0] == 1);
}

test "pop when empty" {
    var s = try Stack(i32).initCapacity(testing.allocator, 32);
    defer s.deinit(testing.allocator);

    try testing.expectError(StackError.Empty, s.pop());
}
