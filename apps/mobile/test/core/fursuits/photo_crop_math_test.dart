import "package:flutter_test/flutter_test.dart";
import "package:tailtag_mobile/core/fursuits/photo_crop_math.dart";

void main() {
  group("CropGeometry", () {
    test("centers a landscape image with cover fit and no upscaling", () {
      const geometry = CropGeometry(
        imageWidth: 4000,
        imageHeight: 2000,
        frameSize: 300,
      );
      expect(geometry.coverScale, closeTo(0.15, 1e-9));
      expect(geometry.baseWidth, closeTo(600, 1e-9));
      expect(geometry.baseHeight, closeTo(300, 1e-9));
      expect(geometry.maxZoom, 4);

      final initial = geometry.initialMatrix();
      expect(geometry.isInitial(initial), isTrue);
      expect(geometry.canZoomOut(initial), isFalse);
      expect(geometry.canZoomIn(initial), isTrue);

      final target = geometry.cropTarget(initial);
      expect(target.sourceRect.left, closeTo(1000, 1e-3));
      expect(target.sourceRect.top, closeTo(0, 1e-3));
      expect(target.sourceRect.width, closeTo(2000, 1e-3));
      expect(target.sourceRect.height, closeTo(2000, 1e-3));
      expect(target.outputSide, 2000);
    });

    test("centers a portrait image and caps output at 2048 px", () {
      const geometry = CropGeometry(
        imageWidth: 3000,
        imageHeight: 4000,
        frameSize: 300,
      );
      final target = geometry.cropTarget(geometry.initialMatrix());
      expect(target.sourceRect.left, closeTo(0, 1e-3));
      expect(target.sourceRect.top, closeTo(500, 1e-3));
      expect(target.sourceRect.width, closeTo(3000, 1e-3));
      expect(target.sourceRect.height, closeTo(3000, 1e-3));
      expect(target.outputSide, 2048);
    });

    test("clamps pan to image edges and never leaves empty bars", () {
      const geometry = CropGeometry(
        imageWidth: 4000,
        imageHeight: 2000,
        frameSize: 300,
      );
      final farRight = geometry.panBy(geometry.initialMatrix(), dx: 500, dy: 0);
      expect(geometry.cropTarget(farRight).sourceRect.left, closeTo(0, 1e-3));

      final farLeft = geometry.panBy(geometry.initialMatrix(), dx: -500, dy: 0);
      expect(geometry.cropTarget(farLeft).sourceRect.left, closeTo(2000, 1e-3));

      final vertical = geometry.panBy(
        geometry.initialMatrix(),
        dx: 0,
        dy: -200,
      );
      expect(geometry.cropTarget(vertical).sourceRect.top, closeTo(0, 1e-3));
    });

    test("zooms around the crop frame center and caps at maxZoom", () {
      const geometry = CropGeometry(
        imageWidth: 4000,
        imageHeight: 2000,
        frameSize: 300,
      );
      final zoomed2x = geometry.zoomBy(geometry.initialMatrix(), 2);
      final target2x = geometry.cropTarget(zoomed2x);
      expect(target2x.sourceRect.left, closeTo(1500, 1e-3));
      expect(target2x.sourceRect.top, closeTo(500, 1e-3));
      expect(target2x.sourceRect.width, closeTo(1000, 1e-3));
      expect(target2x.outputSide, 1000);
      expect(geometry.canZoomOut(zoomed2x), isTrue);
      expect(geometry.canZoomIn(zoomed2x), isTrue);

      final zoomedMax = geometry.zoomBy(zoomed2x, 10);
      expect(zoomedMax.getMaxScaleOnAxis(), closeTo(4, 1e-6));
      expect(geometry.canZoomIn(zoomedMax), isFalse);
    });

    test("floors fractional cropped sides so output never upscales", () {
      const odd = CropGeometry(
        imageWidth: 1001,
        imageHeight: 1001,
        frameSize: 300,
      );
      final zoomed = odd.zoomBy(odd.initialMatrix(), cropZoomStep);
      final target = odd.cropTarget(zoomed);
      // 1001 / 1.25 = 800.8; output must stay <= 800.8 (never 801).
      expect(target.sourceRect.width, closeTo(800.8, 1e-3));
      expect(target.outputSide, 800);
      expect(target.outputSide, lessThanOrEqualTo(target.sourceRect.width));
    });

    test("caps maxZoom so cropped side stays at least 160 px when source is "
        "160 px or larger", () {
      const medium = CropGeometry(
        imageWidth: 500,
        imageHeight: 320,
        frameSize: 300,
      );
      expect(medium.maxZoom, closeTo(2, 1e-6));
      final maxTarget = medium.cropTarget(
        medium.zoomBy(medium.initialMatrix(), 10),
      );
      expect(maxTarget.outputSide, 160);

      const exactFloor = CropGeometry(
        imageWidth: 160,
        imageHeight: 160,
        frameSize: 300,
      );
      expect(exactFloor.maxZoom, 1);
      expect(exactFloor.canZoomIn(exactFloor.initialMatrix()), isFalse);

      // Source smaller than 160 px still allows up to 4x zoom and never
      // upscales at cover fit.
      const tiny = CropGeometry(
        imageWidth: 120,
        imageHeight: 120,
        frameSize: 300,
      );
      expect(tiny.maxZoom, 4);
      expect(tiny.cropTarget(tiny.initialMatrix()).outputSide, 120);
    });

    test("preserves crop center and zoom across frame resize", () {
      const portraitFrame = CropGeometry(
        imageWidth: 2000,
        imageHeight: 1000,
        frameSize: 300,
      );
      final zoomed = portraitFrame.zoomBy(portraitFrame.initialMatrix(), 2);
      final shifted = portraitFrame.panBy(zoomed, dx: 60, dy: -30);
      final before = portraitFrame.cropTarget(shifted);

      const landscapeFrame = CropGeometry(
        imageWidth: 2000,
        imageHeight: 1000,
        frameSize: 200,
      );
      final remapped = landscapeFrame.remapFrom(portraitFrame, shifted);
      final after = landscapeFrame.cropTarget(remapped);

      expect(after.sourceRect.left, closeTo(before.sourceRect.left, 1e-2));
      expect(after.sourceRect.top, closeTo(before.sourceRect.top, 1e-2));
      expect(after.sourceRect.width, closeTo(before.sourceRect.width, 1e-2));
    });
  });

  group("croppedPhotoName", () {
    test("normalizes photo names to .jpg", () {
      expect(croppedPhotoName("suit.png"), "suit.jpg");
      expect(croppedPhotoName("IMG_001.HEIC"), "IMG_001.jpg");
      expect(croppedPhotoName("avatar"), "avatar.jpg");
      expect(croppedPhotoName("  "), "photo.jpg");
    });
  });
}
