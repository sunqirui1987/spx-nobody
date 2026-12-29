// Offline only. Both photos and detected landmarks stay on this Mac.
#import <Foundation/Foundation.h>
#import <Vision/Vision.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        VNDetectFaceLandmarksRequest *request = [VNDetectFaceLandmarksRequest new];
        request.revision = VNDetectFaceLandmarksRequestRevision3;
        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];
        VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithURL:url options:@{}];
        NSError *error = nil;
        if (![handler performRequests:@[request] error:&error] || request.results.count != 1) {
            NSLog(@"Need exactly one face, found %lu. %@", request.results.count, error ?: @"");
            return 1;
        }
        VNFaceObservation *face = request.results.firstObject;
        CGRect box = face.boundingBox;
        for (NSString *key in @[@"faceContour", @"leftEye", @"rightEye", @"leftEyebrow",
                @"rightEyebrow", @"nose", @"noseCrest", @"medianLine", @"outerLips",
                @"innerLips", @"leftPupil", @"rightPupil"]) {
            VNFaceLandmarkRegion2D *region = [face.landmarks valueForKey:key];
            for (NSUInteger i = 0; i < region.pointCount; ++i) {
                CGPoint p = region.normalizedPoints[i];
                printf("%s%lu,%.7f,%.7f\n", key.UTF8String, i,
                    box.origin.x + p.x * box.size.width, 1 - box.origin.y - p.y * box.size.height);
            }
        }
    }
}
