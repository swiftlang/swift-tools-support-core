/*
 This source file is part of the Swift.org open source project

 Copyright (c) 2020 Apple Inc. and the Swift project authors
 Licensed under Apache License v2.0 with Runtime Library Exception

 See http://swift.org/LICENSE.txt for license information
 See http://swift.org/CONTRIBUTORS.txt for Swift project authors
*/

import Foundation
import TSCBasic

struct Bits: RandomAccessCollection {
  var buffer: ByteString

  var startIndex: Int { return 0 }
  var endIndex: Int { return buffer.count * 8 }

  subscript(index: Int) -> UInt8 {
    let byte = buffer.contents[index / 8]
    return (byte >> UInt8(index % 8)) & 1
  }

  func readBits(atOffset offset: Int, count: Int) -> UInt64 {
    precondition(count >= 0 && count <= 64)
    precondition(offset >= 0)
    precondition(offset &+ count >= offset)
    precondition(offset &+ count <= self.endIndex)

    if count == 0 { return 0 }
    return buffer.contents.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
      let startByte = offset >> 3
      let shift = offset & 7
      // Assemble at most eight bytes, then shift away the initial offset.
      // An unaligned 64-bit read spans a ninth byte; its low bits are the
      // result's highest bits and are merged in afterwards so they are
      // not shifted out of the accumulator.
      let byteCount = Swift.min(8, (shift + count + 7) >> 3)
      var result: UInt64 = 0
      for i in (0..<byteCount).reversed() {
        result <<= 8
        result |= UInt64(bytes[startByte + i])
      }
      result >>= UInt64(shift)
      if shift + count > 64 {
        let topBits = shift + count - 64
        let mask: UInt8 = (1 << UInt8(topBits)) &- 1
        result |= UInt64(bytes[startByte + 8] & mask) << UInt64(64 - shift)
      }
      if count < 64 {
        result &= (1 << UInt64(count)) &- 1
      }
      return result
    }
  }

  struct Cursor {
    enum Error: Swift.Error { case bufferOverflow }

    let buffer: Bits
    private var offset: Int = 0

    init(buffer: Bits) {
      self.buffer = buffer
    }
    
    init(buffer: ByteString) {
      self.init(buffer: Bits(buffer: buffer))
    }

    var isAtStart: Bool {
      return offset == buffer.startIndex
    }

    var isAtEnd: Bool {
      return offset == buffer.count
    }

    func peek(_ count: Int) throws -> UInt64 {
      if buffer.count - offset < count { throw Error.bufferOverflow }
      return buffer.readBits(atOffset: offset, count: count)
    }

    mutating func read(_ count: Int) throws -> UInt64 {
      defer { offset += count }
      return try peek(count)
    }

    mutating func read(bytes count: Int) throws -> ArraySlice<UInt8> {
      precondition(count >= 0)
      precondition(offset & 0b111 == 0)
      let newOffset = offset &+ (count << 3)
      precondition(newOffset >= offset)
      if newOffset > buffer.count { throw Error.bufferOverflow }
      defer { offset = newOffset }
      return buffer.buffer.contents.dropFirst(offset >> 3).prefix((newOffset - offset) >> 3)
    }

    mutating func skip(bytes count: Int) throws {
      precondition(count >= 0)
      precondition(offset & 0b111 == 0)
      let newOffset = offset &+ (count << 3)
      precondition(newOffset >= offset)
      if newOffset > buffer.count { throw Error.bufferOverflow }
      offset = newOffset
    }

    mutating func advance(toBitAlignment align: Int) throws {
      precondition(align > 0)
      precondition(offset &+ (align&-1) >= offset)
      precondition(align & (align &- 1) == 0)
      if offset % align == 0 { return }
      offset = (offset &+ align) & ~(align &- 1)
      if offset > buffer.count { throw Error.bufferOverflow }
    }
  }
}
