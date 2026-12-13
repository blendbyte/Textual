/* *********************************************************************
 *                  _____         _               _
 *                 |_   _|____  _| |_ _   _  __ _| |
 *                   | |/ _ \ \/ / __| | | |/ _` | |
 *                   | |  __/>  <| |_| |_| | (_| | |
 *                   |_|\___/_/\_\\__|\__,_|\__,_|_|
 *
 * Copyright (c) 2008 - 2010 Satoshi Nakagawa <psychs AT limechat DOT net>
 * Copyright (c) 2010 - 2018 Codeux Software, LLC & respective contributors.
 *       Please see Acknowledgements.pdf for additional information.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions
 * are met:
 *
 *  * Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 *  * Redistributions in binary form must reproduce the above copyright
 *    notice, this list of conditions and the following disclaimer in the
 *    documentation and/or other materials provided with the distribution.
 *  * Neither the name of Textual, "Codeux Software, LLC", nor the
 *    names of its contributors may be used to endorse or promote products
 *    derived from this software without specific prior written permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE AUTHOR AND CONTRIBUTORS ``AS IS'' AND
 * ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED. IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE LIABLE
 * FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
 * DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
 * OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
 * HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
 * OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
 * SUCH DAMAGE.
 *
 *********************************************************************** */

#import "TXGlobalModels.h"
#import "IRCClient.h"
#import "IRCChannel.h"
#import "TLOFileLoggerPrivate.h"
#import "TLOTranscriptHistory.h"
#import "TLOLocalization.h"
#import "TVCLogLinePrivate.h"

#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

@implementation TLOTranscriptHistory {
	NSString *_lastFilename;
	unsigned long long _endOffset;
	BOOL _console;
}

- (instancetype)initWithItem:(IRCTreeItem *)item
{
	NSString *directory = [TLOFileLogger writePathForItem:item];
	if (directory == nil) {
		return nil;
	}

	if ((self = [super init])) {
		_directory = [directory copy];
		_console = (item.associatedChannel == nil);
		_snapshotDate = [NSDate date];
		_lastFilename = [TXFormattedTimestamp(_snapshotDate, @"%Y-%m-%d") stringByAppendingPathExtension:@"txt"];
		NSString *lastFile = [_directory stringByAppendingPathComponent:_lastFilename];
		_endOffset = [[[NSFileManager defaultManager] attributesOfItemAtPath:lastFile error:NULL] fileSize];
	}
	return self;
}

/* Match only standalone logger records, before parsing nicknames. Older logs
   can have different lengths of dash padding around the same localized text. */
static BOOL IsSessionMarker(NSString *body)
{
	if (![body hasPrefix:@"---"] || ![body hasSuffix:@"---"]) {
		return NO;
	}

	static NSSet<NSString *> *labels;
	static NSCharacterSet *padding;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		padding = [NSCharacterSet characterSetWithCharactersInString:@"-"];
		labels = [NSSet setWithObjects:[TXTLS(@"IRC[qrg-ua]") stringByTrimmingCharactersInSet:padding],
			[TXTLS(@"IRC[d5d-uy]") stringByTrimmingCharactersInSet:padding], nil];
	});
	return [labels containsObject:[body stringByTrimmingCharactersInSet:padding]];
}

+ (BOOL)isCachedSessionMarker:(TVCLogLine *)line
{
	if (!line.isTranscriptLine) {
		return NO;
	}
	if (line.nickname == nil) {
		return IsSessionMarker(line.messageBody);
	}

	/* The original importer parsed the opening dashes as a notice sender. */
	if (line.lineType == TVCLogLineTypeNotice && [line.nickname hasPrefix:@"--"]) {
		return IsSessionMarker([NSString stringWithFormat:@"-%@- %@", line.nickname, line.messageBody]);
	}
	return NO;
}

/* The writer uses a fixed timestamp independent of the selected theme.
   Keep unrecognized message bodies verbatim, including server events. */
- (TVCLogLine *)lineFromData:(NSData *)data filename:(NSString *)filename offset:(off_t)offset formatter:(NSDateFormatter *)formatter
{
	NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
	NSRange end = [text rangeOfString:@"] "];
	if (text == nil || ![text hasPrefix:@"["] || end.location == NSNotFound || end.location < 2) {
		return nil;
	}

	NSDate *date = [formatter dateFromString:[text substringWithRange:NSMakeRange(1, end.location - 1)]];
	if (date == nil) {
		return nil;
	}

	NSString *body = [text substringFromIndex:NSMaxRange(end)];
	if ([body hasSuffix:@"\r"]) {
		body = [body substringToIndex:body.length - 1];
	}
	if (body.length == 0 || [body isEqualToString:@" "] || IsSessionMarker(body)) {
		return nil;
	}

	NSString *nick = nil;
	TVCLogLineType type = TVCLogLineTypeDebug;
	NSString *delimiter = nil;
	NSUInteger start = 1;
	if (!_console && [body hasPrefix:@"<"]) {
		delimiter = @"> ";
		type = TVCLogLineTypePrivateMessage;
	} else if (!_console && [body hasPrefix:@"• "]) {
		start = 2;
		delimiter = @": ";
		type = TVCLogLineTypeAction;
	} else if (!_console && [body hasPrefix:@"-"]) {
		delimiter = @"- ";
		type = TVCLogLineTypeNotice;
	}
	if (delimiter) {
		NSRange close = [body rangeOfString:delimiter options:0 range:NSMakeRange(start, body.length - start)];
		if (close.location != NSNotFound && close.location > start) {
			NSString *candidate = [body substringWithRange:NSMakeRange(start, close.location - start)];
			if ([candidate rangeOfCharacterFromSet:NSCharacterSet.whitespaceCharacterSet].location == NSNotFound) {
				if (type == TVCLogLineTypePrivateMessage) {
					NSUInteger prefix = [candidate rangeOfCharacterFromSet:
						[[NSCharacterSet characterSetWithCharactersInString:@"~&@%+"] invertedSet]].location;
					if (prefix != NSNotFound) {
						candidate = [candidate substringFromIndex:prefix];
					}
				}
				nick = candidate;
				body = [body substringFromIndex:NSMaxRange(close)];
			}
		}
	}
	NSString *identifier = [NSString stringWithFormat:@"transcript-%@-%lld-%@", filename.stringByDeletingPathExtension, offset, data.sha256];
	return [TVCLogLine transcriptLineWithIdentifier:identifier date:date messageBody:body nickname:nick
										   lineType:(nick ? type : TVCLogLineTypeDebug)];
}

/* A log entry can contain newlines. Identify the next timestamp before
   splitting, so continuation lines stay with the original message. */
static BOOL StartsTranscriptEntry(int fd, off_t offset, const uint8_t *buffer, size_t available)
{
	uint8_t prefix[20];
	if (available < sizeof(prefix)) {
		if (pread(fd, prefix, sizeof(prefix), offset) != sizeof(prefix)) {
			return NO;
		}
		buffer = prefix;
	}
	return buffer[0] == '[' && buffer[5] == '-' && buffer[8] == '-' &&
		buffer[11] == 'T' && buffer[14] == ':' && buffer[17] == ':';
}

- (void)readFile:(int)fd name:(NSString *)name until:(off_t)end
	   formatter:(NSDateFormatter *)formatter into:(NSMutableArray<TVCLogLine *> *)result limit:(NSUInteger)limit
{
	uint8_t bytes[16384];
	off_t recordEnd = end;

	/* Walk backwards in blocks. Decode only complete records, including when
	   a multibyte character falls across a block boundary. */
	while (end > 0 && result.count < limit) {
		off_t start = MAX(0, end - (off_t)sizeof(bytes));
		ssize_t length = pread(fd, bytes, end - start, start);
		if (length != end - start) {
			break;
		}
		for (ssize_t i = length - 1; i >= 0 && result.count < limit; --i) {
			if (bytes[i] != '\n' && start + i != 0) {
				continue;
			}
			off_t offset = start + i + (bytes[i] == '\n' ? 1 : 0);
			off_t size = recordEnd - offset;
			if (size == 0) {
				recordEnd = start + i;
				continue;
			}
			const uint8_t *record = bytes + (offset - start);
			if (!StartsTranscriptEntry(fd, offset, record, (size_t)(end - offset))) {
				continue;
			}
			if (size <= 1024 * 1024) {
				@autoreleasepool {
					NSData *data;
					if (recordEnd <= end) {
						data = [NSData dataWithBytes:record length:(NSUInteger)size];
					} else {
						NSMutableData *full = [NSMutableData dataWithLength:(NSUInteger)size];
						data = (pread(fd, full.mutableBytes, size, offset) == size ? full : nil);
					}
					TVCLogLine *line = data ? [self lineFromData:data filename:name offset:offset formatter:formatter] : nil;
					if (line) {
						[result addObject:line];
					}
				}
			}
			recordEnd = start + i;
		}
		end = start;
	}
}

- (NSArray<TVCLogLine *> *)readLastLines:(NSUInteger)limit
{
	NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.directory error:NULL];
	NSArray *ascending = [names sortedArrayUsingSelector:@selector(compare:)];
	NSPredicate *dailyFile = [NSPredicate predicateWithFormat:@"SELF MATCHES %@", @"[0-9]{4}-[0-9]{2}-[0-9]{2}\\.txt"];
	NSDateFormatter *formatter = [NSDateFormatter new];
	formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
	formatter.dateFormat = @"yyyy-MM-dd'T'HH:mm:ssZ";

	NSMutableArray *result = [NSMutableArray array];
	for (NSString *name in ascending.reverseObjectEnumerator) {
		if (result.count >= limit) {
			break;
		}
		if ([name compare:_lastFilename] == NSOrderedDescending || ![dailyFile evaluateWithObject:name]) {
			continue;
		}
		NSString *path = [self.directory stringByAppendingPathComponent:name];
		int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK);
		if (fd < 0) {
			continue;
		}
		@try {
			struct stat statbuf;
			if (fstat(fd, &statbuf) == 0 && S_ISREG(statbuf.st_mode)) {
				off_t end = [name isEqualToString:_lastFilename] ? MIN(statbuf.st_size, (off_t)_endOffset) : statbuf.st_size;
				[self readFile:fd name:name until:end formatter:formatter into:result limit:limit];
			}
		} @finally {
			close(fd);
		}
	}
	return result.reverseObjectEnumerator.allObjects;
}

@end
