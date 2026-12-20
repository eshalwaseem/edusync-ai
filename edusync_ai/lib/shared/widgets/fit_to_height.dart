import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';


class FitToHeight extends SingleChildRenderObjectWidget {
  const FitToHeight({
    super.key,
    required this.height,
    this.minScale = 0.75,
    super.child,
  });

  final double height;
  final double minScale;

  @override
  RenderFitToHeight createRenderObject(BuildContext context) =>
      RenderFitToHeight(height: height, minScale: minScale);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFitToHeight renderObject,
  ) {
    renderObject
      ..height = height
      ..minScale = minScale;
  }
}

class RenderFitToHeight extends RenderProxyBox {
  RenderFitToHeight({required double height, required double minScale})
      : _height = height,
        _minScale = minScale;

  double _height;
  double get height => _height;
  set height(double value) {
    if (value == _height) return;
    _height = value;
    markNeedsLayout();
  }

  double _minScale;
  double get minScale => _minScale;
  set minScale(double value) {
    if (value == _minScale) return;
    _minScale = value;
    markNeedsLayout();
  }

  /// Scale used in the last layout (1 = full size).
  double get scale => _scale;
  double _scale = 1;

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void performLayout() {
    final child = this.child;
    final width = constraints.maxWidth;
    if (child == null) {
      size = constraints.constrain(Size(width, _height));
      return;
    }

    var scale = 1.0;
    child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    var childHeight = child.size.height;

    // A few passes: laying out wider lets text wrap less, which changes the
    // height, which changes the scale. This settles within 2-3 passes.
    for (var pass = 0; pass < 4 && childHeight * scale > _height + 0.5; pass++) {
      scale = math.max(_minScale, _height / childHeight);
      child.layout(
        BoxConstraints.tightFor(width: width / scale),
        parentUsesSize: true,
      );
      childHeight = child.size.height;
      if (scale == _minScale) break;
    }

    _scale = scale;
    size = constraints.constrain(
      Size(width, math.max(_height, childHeight * scale)),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(Size(constraints.maxWidth, _height));

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (_scale == 1) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer is TransformLayer ? layer! as TransformLayer : null,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (result, position) => child.hitTest(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(_transform);
  }
}
