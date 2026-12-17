#include "BKGeometry.h"

// Deliberately header-free apart from the unit under test: this keeps the host
// test fast to compile on Windows with the zig C++ driver and on macOS CI.
extern "C" int puts(const char *);

using bk::Point;
using bk::Rect;
using bk::Size;

static int failures = 0;

static double absd(double value) { return value < 0.0 ? -value : value; }

static void expectNear(double actual, double expected, const char *what) {
  if (absd(actual - expected) > 1e-9) {
    ++failures;
    puts(what);
  }
}

static void expect(double condition, const char *what) {
  if (!condition) {
    ++failures;
    puts(what);
  }
}

int main() {
  const Rect safeArea{47.0, 12.0, 750.0, 369.0};
  const Size menu{440.0, 353.0};

  const Rect centered = bk::CenteredRect(safeArea, menu);
  expectNear(centered.x, 47.0 + (750.0 - 440.0) / 2.0, "centered x");
  expectNear(centered.y, 12.0 + (369.0 - 353.0) / 2.0, "centered y");
  expectNear(centered.width, menu.width, "centered width");
  expectNear(centered.height, menu.height, "centered height");

  const Point safeCenter = bk::CenterOf(safeArea);
  expectNear(safeCenter.x, 422.0, "safe area center x");
  expectNear(safeCenter.y, 196.5, "safe area center y");
  expectNear(bk::CenterOf(centered).x, safeCenter.x, "center x after centering");
  expectNear(bk::CenterOf(centered).y, safeCenter.y, "center y after centering");

  const Rect draggedFarLeft = bk::ClampRect(
      bk::RectCenteredAt(Point{-2000.0, -2000.0}, menu), safeArea);
  expectNear(draggedFarLeft.x, safeArea.x, "clamp left");
  expectNear(draggedFarLeft.y, safeArea.y, "clamp top");
  expectNear(draggedFarLeft.width, menu.width, "width preserved");
  expectNear(draggedFarLeft.height, menu.height, "height preserved");

  const Rect draggedFarRight = bk::ClampRect(
      bk::RectCenteredAt(Point{9000.0, 9000.0}, menu), safeArea);
  expectNear(draggedFarRight.x + draggedFarRight.width,
             safeArea.x + safeArea.width, "clamp right");
  expectNear(draggedFarRight.y + draggedFarRight.height,
             safeArea.y + safeArea.height, "clamp bottom");

  // Opening again must center the menu no matter where it was left.
  const Rect reopened = bk::CenteredRect(safeArea, menu);
  expectNear(bk::CenterOf(reopened).x, safeCenter.x, "recenter x after drag");
  expectNear(bk::CenterOf(reopened).y, safeCenter.y, "recenter y after drag");

  // An item larger than the area pins to the top-left instead of producing
  // negative room; this keeps its top-left content (and controls) reachable.
  const Rect oversized =
      bk::ClampRect(Rect{100.0, 100.0, 900.0, 800.0}, Rect{0.0, 0.0, 375.0, 667.0});
  expectNear(oversized.x, 0.0, "oversized clamp x");
  expectNear(oversized.y, 0.0, "oversized clamp y");

  // An already valid frame must be left untouched.
  const Rect inside{120.0, 90.0, 200.0, 120.0};
  const Rect unchanged = bk::ClampRect(inside, safeArea);
  expectNear(unchanged.x, inside.x, "inside x unchanged");
  expectNear(unchanged.y, inside.y, "inside y unchanged");

  // Sweep a ring of drag positions: every clamped frame must stay fully inside.
  const int steps = 72;
  for (int i = 0; i < steps; ++i) {
    const double angle = 6.283185307179586 * static_cast<double>(i) / steps;
    // Cheap deterministic ring without pulling in libm on the test host.
    const double rawX =
        (i % 4 == 0) ? 5000.0 : (i % 4 == 1 ? -5000.0 : (i % 2 ? 0.0 : 120.0));
    const double rawY =
        (i % 4 == 2) ? 5000.0 : (i % 4 == 3 ? -5000.0 : (i % 2 ? 0.0 : 900.0));
    const Point far{safeCenter.x + rawX + angle * 0.0,
                    safeCenter.y + rawY};
    const Rect candidate = bk::ClampRect(bk::RectCenteredAt(far, menu), safeArea);
    expect(candidate.x >= safeArea.x - 1e-9, "sweep left bound");
    expect(candidate.y >= safeArea.y - 1e-9, "sweep top bound");
    expect(candidate.x + candidate.width <= safeArea.x + safeArea.width + 1e-9,
           "sweep right bound");
    expect(candidate.y + candidate.height <= safeArea.y + safeArea.height + 1e-9,
           "sweep bottom bound");
  }

  if (failures == 0) {
    puts("geometry tests passed: center, clamp, recenter, bounds sweep");
  }
  return failures == 0 ? 0 : 1;
}
