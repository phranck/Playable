//
//  LWPodcastLanguage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastLanguage.h"
#import "Macros.h"

@import NaturalLanguage;

/// How certain the system has to be. Mixed texts, such as a German one full of English terms, stay below it.
static const double kCertainty = 0.9;
/// The shortest description that says something about the language, in characters.
static const NSUInteger kShortestText = 40;

@implementation LWPodcastLanguage

+ (BOOL)isEnglish:(LWShelfPodcast *)podcast {
    if (podcast.language.length > 0) {
        let parts = [podcast.language.lowercaseString componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"-_"]];
        return [parts.firstObject isEqualToString:NLLanguageEnglish];
    }
    if (podcast.text.length < kShortestText) return NO;

    let recognizer = NLLanguageRecognizer.new;
    [recognizer processString:[NSString stringWithFormat:@"%@\n%@", podcast.name, podcast.text]];
    return [recognizer languageHypothesesWithMaximum:1][NLLanguageEnglish].doubleValue >= kCertainty;
}

+ (void)examinePodcast:(LWShelfPodcast *)podcast completion:(void (^)(BOOL))done {
    static NSMutableDictionary<NSString *, NSNumber *> *answers;
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        answers = NSMutableDictionary.new;
        queue = dispatch_queue_create("work.layered.playable.language", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INITIATED, 0));
    });

    let identifier = podcast.identifier;
    if (answers[identifier]) {
        done(answers[identifier].boolValue);
        return;
    }
    dispatch_async(queue, ^{
        let isEnglish = [self isEnglish:podcast];
        dispatch_async(dispatch_get_main_queue(), ^{
            // Two sizes may have asked at the same time. The first answer stays.
            if (!answers[identifier]) answers[identifier] = @(isEnglish);
            done(answers[identifier].boolValue);
        });
    });
}

@end
