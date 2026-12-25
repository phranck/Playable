//
//  LWForeignXML.h
//  Reads XML that somebody else has written.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 The delegate of a parser that no file can keep busy.

 A single tag with very many attributes occupies the parser for minutes without one callback. So every tag is measured
 before the parser sees the file, and the processor time is limited whilst it reads. Entities of the file's own are
 refused, because a few nested ones fill the memory. External ones are never loaded.
 */
@interface LWForeignXMLReader : NSObject <NSXMLParserDelegate>

/// Whether names are told together with their namespaces.
@property (nonatomic) BOOL knowsNamespaces;

/// Whether the file was refused, for its form or because it took too long. What was read of it is of no use.
@property (nonatomic, readonly, getter=isHostile) BOOL hostile;

/**
 Reads a file on the thread of the caller.

 @param data          The file, in any usual encoding.
 @param processorTime How much time of a processor it may take, in seconds.
 @return Whether it was read up to its end.
 */
- (BOOL)read:(NSData *)data within:(NSTimeInterval)processorTime;

/**
 Asked by a subclass in every callback that can come very often.

 @param parser The parser, which is stopped once the time is used up.
 @return Whether to go on.
 */
- (BOOL)hasTimeFor:(NSXMLParser *)parser;

/// Refuses the file and stops the parser.
/// @param parser The parser.
- (void)refuse:(NSXMLParser *)parser;

@end

NS_ASSUME_NONNULL_END
