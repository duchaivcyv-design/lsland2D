#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Vision/Vision.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>

// THAY MẬT KHẨU MÀN HÌNH KHÓA CỦA BẠN VÀO ĐÂY ĐỂ TỰ ĐỘNG MỞ KHÓA
static NSString * const kSavedPasscode = @"123456";
static NSString * const kEnrolledFeaturePrintKey = @"IslandFace2D_EnrolledFeaturePrint";
static NSString * const kUnlockTriggerNotification = @"com.custom.islandface2d.triggerUnlock";

@interface SBLockScreenManager : NSObject
+ (id)sharedInstance;
- (BOOL)isUILocked;
- (BOOL)attemptUnlockWithPasscode:(id)passcode;
- (BOOL)attemptUnlockWithPasscode:(id)passcode finishUIUnlock:(BOOL)finish;
@end

@interface SBDashBoardViewController : UIViewController
@end

@interface SBCoverSheetPrimarySlidingViewController : UIViewController
@end

@interface IslandFaceController : NSObject <AVCaptureVideoDataOutputSampleBufferDelegate>
@property (nonatomic, strong) AVCaptureSession *session;
@property (nonatomic, strong) UIView *islandContainer;
@property (nonatomic, strong) UIVisualEffectView *blurCard;
@property (nonatomic, strong) UIImageView *statusIcon;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *enrollButton;
@property (nonatomic, strong) NSLayoutConstraint *widthConstraint;
@property (nonatomic, strong) NSLayoutConstraint *heightConstraint;
@property (nonatomic, assign) BOOL isScanning;
@property (nonatomic, assign) BOOL enrollNextValidFace;
+ (instancetype)shared;
- (void)attachAndScanInView:(UIView *)hostView;
- (void)stopScan;
- (void)triggerUnlockAnimation;
@end

@implementation IslandFaceController

+ (instancetype)shared {
    static IslandFaceController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[IslandFaceController alloc] init];
        [[NSNotificationCenter defaultCenter] addObserver:instance
                                                 selector:@selector(triggerUnlockAnimation)
                                                     name:kUnlockTriggerNotification
                                                   object:nil];
    });
    return instance;
}

- (VNFeaturePrintObservation *)loadEnrolledFeaturePrint {
    NSData *data = [[NSUserDefaults standardUserDefaults] objectForKey:kEnrolledFeaturePrintKey];
    if (!data) return nil;
    NSError *err = nil;
    VNFeaturePrintObservation *obs = [NSKeyedUnarchiver unarchivedObjectOfClass:[VNFeaturePrintObservation class]
                                                                       fromData:data
                                                                          error:&err];
    return err ? nil : obs;
}

- (void)saveEnrolledFeaturePrint:(VNFeaturePrintObservation *)obs {
    if (!obs) return;
    NSError *err = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:obs requiringSecureCoding:YES error:&err];
    if (data && !err) {
        [[NSUserDefaults standardUserDefaults] setObject:data forKey:kEnrolledFeaturePrintKey];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
}

- (UIImage *)symbolImageWithName:(NSString *)name fallback:(NSString *)fallbackName {
    UIImage *img = [UIImage systemImageNamed:name];
    if (!img && fallbackName) {
        img = [UIImage systemImageNamed:fallbackName];
    }
    return img;
}

- (CGFloat)topSafeOffsetForView:(UIView *)hostView {
    if (@available(iOS 11.0, *)) {
        CGFloat topInset = hostView.safeAreaInsets.top;
        if (topInset > 24.0) {
            return topInset - 14.0;
        }
    }
    return 24.0;
}

- (void)ensureIslandUIInView:(UIView *)hostView {
    if (!hostView) return;

    if (!self.islandContainer) {
        self.islandContainer = [[UIView alloc] init];
        self.islandContainer.translatesAutoresizingMaskIntoConstraints = NO;
        self.islandContainer.backgroundColor = [UIColor blackColor];
        if (@available(iOS 13.0, *)) {
            self.islandContainer.layer.cornerCurve = kCACornerCurveContinuous;
        }
        self.islandContainer.layer.cornerRadius = 20.0;
        self.islandContainer.clipsToBounds = YES;
        self.islandContainer.layer.borderWidth = 0.8;
        self.islandContainer.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.22].CGColor;

        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        self.blurCard = [[UIVisualEffectView alloc] initWithEffect:blur];
        self.blurCard.translatesAutoresizingMaskIntoConstraints = NO;
        [self.islandContainer addSubview:self.blurCard];

        self.statusIcon = [[UIImageView alloc] initWithImage:[self symbolImageWithName:@"faceid" fallback:@"lock.fill"]];
        self.statusIcon.tintColor = [UIColor systemCyanColor];
        self.statusIcon.contentMode = UIViewContentModeScaleAspectFit;
        self.statusIcon.translatesAutoresizingMaskIntoConstraints = NO;

        self.statusLabel = [[UILabel alloc] init];
        self.statusLabel.text = @"Quét Face 2D...";
        self.statusLabel.textColor = [UIColor whiteColor];
        self.statusLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
        self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;

        [self.blurCard.contentView addSubview:self.statusIcon];
        [self.blurCard.contentView addSubview:self.statusLabel];

        [NSLayoutConstraint activateConstraints:@[
            [self.blurCard.topAnchor constraintEqualToAnchor:self.islandContainer.topAnchor],
            [self.blurCard.bottomAnchor constraintEqualToAnchor:self.islandContainer.bottomAnchor],
            [self.blurCard.leadingAnchor constraintEqualToAnchor:self.islandContainer.leadingAnchor],
            [self.blurCard.trailingAnchor constraintEqualToAnchor:self.islandContainer.trailingAnchor],

            [self.statusIcon.leadingAnchor constraintEqualToAnchor:self.blurCard.contentView.leadingAnchor constant:14.0],
            [self.statusIcon.centerYAnchor constraintEqualToAnchor:self.blurCard.contentView.centerYAnchor],
            [self.statusIcon.widthAnchor constraintEqualToConstant:20.0],
            [self.statusIcon.heightAnchor constraintEqualToConstant:20.0],

            [self.statusLabel.leadingAnchor constraintEqualToAnchor:self.statusIcon.trailingAnchor constant:8.0],
            [self.statusLabel.trailingAnchor constraintEqualToAnchor:self.blurCard.contentView.trailingAnchor constant:-14.0],
            [self.statusLabel.centerYAnchor constraintEqualToAnchor:self.blurCard.contentView.centerYAnchor]
        ]];
    }

    if (!self.enrollButton) {
        self.enrollButton = [UIButton buttonWithType:UIButtonTypeSystem];
        self.enrollButton.translatesAutoresizingMaskIntoConstraints = NO;
        self.enrollButton.titleLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
        [self.enrollButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        self.enrollButton.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.5];
        self.enrollButton.layer.cornerRadius = 13.0;
        if (@available(iOS 15.0, *)) {
            UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
            config.contentInsets = NSDirectionalEdgeInsetsMake(5.0, 11.0, 5.0, 11.0);
            self.enrollButton.configuration = config;
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            self.enrollButton.contentEdgeInsets = UIEdgeInsetsMake(5.0, 11.0, 5.0, 11.0);
#pragma clang diagnostic pop
        }
        [self.enrollButton addTarget:self action:@selector(onEnrollTapped) forControlEvents:UIControlEventTouchUpInside];
    }

    CGFloat topOffset = [self topSafeOffsetForView:hostView];

    if (self.islandContainer.superview != hostView) {
        [self.islandContainer removeFromSuperview];
        [hostView addSubview:self.islandContainer];

        self.widthConstraint = [self.islandContainer.widthAnchor constraintEqualToConstant:126.0];
        self.heightConstraint = [self.islandContainer.heightAnchor constraintEqualToConstant:34.0];

        [NSLayoutConstraint activateConstraints:@[
            [self.islandContainer.topAnchor constraintEqualToAnchor:hostView.topAnchor constant:topOffset],
            [self.islandContainer.centerXAnchor constraintEqualToAnchor:hostView.centerXAnchor],
            self.widthConstraint,
            self.heightConstraint
        ]];
    }

    if (self.enrollButton.superview != hostView) {
        [self.enrollButton removeFromSuperview];
        [hostView addSubview:self.enrollButton];
        [NSLayoutConstraint activateConstraints:@[
            [self.enrollButton.topAnchor constraintEqualToAnchor:hostView.topAnchor constant:(topOffset + 2.0)],
            [self.enrollButton.trailingAnchor constraintEqualToAnchor:hostView.trailingAnchor constant:-14.0]
        ]];
    }

    BOOL hasSample = ([self loadEnrolledFeaturePrint] != nil);
    [self.enrollButton setTitle:(hasSample ? @"Cập nhật mặt" : @"Lưu mặt") forState:UIControlStateNormal];
}

- (void)expandIslandWithIcon:(NSString *)iconName fallback:(NSString *)fallback tint:(UIColor *)tint text:(NSString *)text {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.statusIcon.image = [self symbolImageWithName:iconName fallback:fallback];
        self.statusIcon.tintColor = tint;
        self.statusLabel.text = text;

        self.widthConstraint.constant = 186.0;
        self.heightConstraint.constant = 40.0;
        self.islandContainer.layer.cornerRadius = 20.0;

        [UIView animateWithDuration:0.45
                              delay:0.0
             usingSpringWithDamping:0.64
              initialSpringVelocity:0.75
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            [self.islandContainer.superview layoutIfNeeded];
            self.islandContainer.transform = CGAffineTransformMakeScale(1.04, 1.04);
        } completion:^(BOOL finished) {
            [UIView animateWithDuration:0.22
                                  delay:0.0
                 usingSpringWithDamping:0.75
                  initialSpringVelocity:0.4
                                options:0
                             animations:^{
                self.islandContainer.transform = CGAffineTransformIdentity;
            } completion:nil];
        }];
    });
}

- (void)collapseIsland {
    dispatch_async(dispatch_get_main_queue(), ^{
        self.widthConstraint.constant = 126.0;
        self.heightConstraint.constant = 34.0;
        self.islandContainer.layer.cornerRadius = 17.0;

        [UIView animateWithDuration:0.35
                              delay:0.0
             usingSpringWithDamping:0.78
              initialSpringVelocity:0.4
                            options:UIViewAnimationOptionAllowUserInteraction
                         animations:^{
            [self.islandContainer.superview layoutIfNeeded];
        } completion:nil];
    });
}

- (void)onEnrollTapped {
    self.enrollNextValidFace = YES;
    [self.enrollButton setTitle:@"Đang quét..." forState:UIControlStateNormal];
    [self expandIslandWithIcon:@"viewfinder" fallback:@"camera.viewfinder" tint:[UIColor systemYellowColor] text:@"Đang lưu mẫu..."];
    if (!self.isScanning && self.islandContainer.superview) {
        [self attachAndScanInView:self.islandContainer.superview];
    }
}

- (void)performSafeSpringBoardUnlock {
    SBLockScreenManager *lsManager = [%c(SBLockScreenManager) sharedInstance];
    if (!lsManager || ![lsManager isUILocked]) return;

    SEL selFinish = @selector(attemptUnlockWithPasscode:finishUIUnlock:);
    SEL selSimple = @selector(attemptUnlockWithPasscode:);

    if ([lsManager respondsToSelector:selFinish]) {
        ((BOOL (*)(id, SEL, id, BOOL))objc_msgSend)(lsManager, selFinish, kSavedPasscode, YES);
    } else if ([lsManager respondsToSelector:selSimple]) {
        ((BOOL (*)(id, SEL, id))objc_msgSend)(lsManager, selSimple, kSavedPasscode);
    }
}

- (void)triggerUnlockAnimation {
    self.isScanning = NO;
    [self stopCameraSessionOnly];
    [self expandIslandWithIcon:@"checkmark.seal.fill" fallback:@"lock.open.fill" tint:[UIColor systemGreenColor] text:@"Đã mở khóa"];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.38 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self performSafeSpringBoardUnlock];
    });
}

- (void)stopCameraSessionOnly {
    if (self.session && self.session.isRunning) {
        [self.session stopRunning];
    }
    self.session = nil;
}

- (void)attachAndScanInView:(UIView *)hostView {
    [self ensureIslandUIInView:hostView];
    if (self.isScanning) return;
    self.isScanning = YES;

    if (![self loadEnrolledFeaturePrint]) {
        self.enrollNextValidFace = YES;
        [self expandIslandWithIcon:@"viewfinder" fallback:@"camera.viewfinder" tint:[UIColor systemYellowColor] text:@"Lưu mặt đầu..."];
    } else {
        [self expandIslandWithIcon:@"faceid" fallback:@"lock.fill" tint:[UIColor systemCyanColor] text:@"Quét Face 2D..."];
    }

    AVCaptureDevice *frontCam = [AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera
                                                                  mediaType:AVMediaTypeVideo
                                                                   position:AVCaptureDevicePositionFront];
    if (!frontCam) {
        [self expandIslandWithIcon:@"exclamationmark.triangle.fill" fallback:@"xmark.circle.fill" tint:[UIColor systemRedColor] text:@"Lỗi Camera"];
        self.isScanning = NO;
        return;
    }

    NSError *error = nil;
    AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:frontCam error:&error];
    if (!input || error) {
        self.isScanning = NO;
        return;
    }

    self.session = [[AVCaptureSession alloc] init];
    self.session.sessionPreset = AVCaptureSessionPreset640x480;
    if ([self.session canAddInput:input]) {
        [self.session addInput:input];
    }

    AVCaptureVideoDataOutput *output = [[AVCaptureVideoDataOutput alloc] init];
    output.alwaysDiscardsLateVideoFrames = YES;
    dispatch_queue_t camQueue = dispatch_queue_create("com.custom.islandface2d.queue", DISPATCH_QUEUE_SERIAL);
    [output setSampleBufferDelegate:self queue:camQueue];

    if ([self.session canAddOutput:output]) {
        [self.session addOutput:output];
    }

    dispatch_async(camQueue, ^{
        [self.session startRunning];
    });

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self.isScanning) {
            self.isScanning = NO;
            [self stopCameraSessionOnly];
            [self expandIslandWithIcon:@"lock.fill" fallback:@"lock.fill" tint:[UIColor systemOrangeColor] text:@"Không khớp mặt"];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.9 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self collapseIsland];
            });
        }
    });
}

- (void)stopScan {
    self.isScanning = NO;
    self.enrollNextValidFace = NO;
    [self stopCameraSessionOnly];
    [self collapseIsland];
}

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer fromConnection:(AVCaptureConnection *)connection {
    if (!self.isScanning) return;

    CVPixelBufferRef pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!pixelBuffer) return;

    VNDetectFaceLandmarksRequest *faceRequest = [[VNDetectFaceLandmarksRequest alloc] initWithCompletionHandler:^(VNRequest *request, NSError *error) {
        if (error || !self.isScanning) return;

        VNFaceObservation *validFace = nil;
        for (VNFaceObservation *face in request.results) {
            if (face.confidence > 0.88 && face.landmarks.leftEye && face.landmarks.rightEye) {
                validFace = face;
                break;
            }
        }
        if (!validFace) return;

        VNGenerateImageFeaturePrintRequest *fpRequest = [[VNGenerateImageFeaturePrintRequest alloc] init];
        // Ghim revision 1 để tương thích đồng nhất trên cả iOS 15 và iOS 16.0 - 16.7.16
        fpRequest.revision = VNGenerateImageFeaturePrintRequestRevision1;

        VNImageRequestHandler *fpHandler = [[VNImageRequestHandler alloc] initWithCVPixelBuffer:pixelBuffer
                                                                                     orientation:kCGImagePropertyOrientationLeftMirrored
                                                                                         options:@{}];
        NSError *fpErr = nil;
        [fpHandler performRequests:@[fpRequest] error:&fpErr];
        VNFeaturePrintObservation *currentPrint = fpRequest.results.firstObject;
        if (!currentPrint || fpErr) return;

        if (self.enrollNextValidFace) {
            self.enrollNextValidFace = NO;
            self.isScanning = NO;
            [self saveEnrolledFeaturePrint:currentPrint];
            [self stopCameraSessionOnly];
            dispatch_async(dispatch_get_main_queue(), ^{
                [self.enrollButton setTitle:@"Đã lưu ✓" forState:UIControlStateNormal];
            });
            [self expandIslandWithIcon:@"checkmark.circle.fill" fallback:@"checkmark" tint:[UIColor systemGreenColor] text:@"Đã lưu mẫu"];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self collapseIsland];
            });
            return;
        }

        VNFeaturePrintObservation *enrolledPrint = [self loadEnrolledFeaturePrint];
        if (!enrolledPrint) return;

        float distance = 1.0f;
        NSError *distErr = nil;
        [enrolledPrint computeDistance:&distance toFeaturePrintObservation:currentPrint error:&distErr];

        if (!distErr && distance < 0.55f) {
            [self triggerUnlockAnimation];
        }
    }];

    faceRequest.revision = VNDetectFaceLandmarksRequestRevision3;

    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCVPixelBuffer:pixelBuffer
                                                                             orientation:kCGImagePropertyOrientationLeftMirrored
                                                                                 options:@{}];
    [handler performRequests:@[faceRequest] error:nil];
}

@end

%hook SBDashBoardViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    SBLockScreenManager *lsManager = [%c(SBLockScreenManager) sharedInstance];
    if ([lsManager isUILocked]) {
        [[IslandFaceController shared] attachAndScanInView:self.view];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    [[IslandFaceController shared] stopScan];
}

%end
