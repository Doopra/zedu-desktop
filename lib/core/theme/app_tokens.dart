import 'package:zedu/core/core.dart';

/// Spacing values from `docs/STYLE_GUIDE.md` section 3. Use only these.
abstract final class AppSpacing {
  static const double s2 = 2;
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s28 = 28;
  static const double s32 = 32;
  static const double s40 = 40;
  static const double s48 = 48;
}

/// Corner radii from `docs/STYLE_GUIDE.md` section 4.
abstract final class AppRadii {
  static const double r4 = 4;
  static const double r6 = 6;
  static const double r8 = 8;
  static const double r12 = 12;

  /// Radius of a rounded-square avatar of [size] (36 → 8, 24 → 6, 20 → 4).
  static double avatar(double size) {
    if (size >= 32) return r8;
    if (size >= 24) return r6;
    return r4;
  }
}

/// Element sizes from `docs/STYLE_GUIDE.md` section 5.
abstract final class AppSizes {
  static const double icon16 = 16;
  static const double icon20 = 20;
  static const double avatar16 = 16;
  static const double avatar20 = 20;
  static const double avatar24 = 24;
  static const double avatar36 = 36;
  static const double hit28 = 28;
  static const double hit36 = 36;

  /// Sidebar row height (section 6.3).
  static const double sidebarRow = 28;

  /// Sidebar list rows (section 6.3), measured from Slack's sidebar: the row
  /// is inset 8 from the sidebar edge, its icon box starts 23 further in, is
  /// 18 wide, and the name follows 7 after it, so names start 56 px from the
  /// sidebar edge and a 14 px glyph or 16 px avatar sits at 32-33.
  static const double sidebarRowLead = 23;
  static const double sidebarIconBox = 18;
  static const double sidebarIconGap = 7;

  /// Section header rows (section 6.3): a 16 px icon box 8 px into the row,
  /// then 8 px to the label, which starts 40 px from the sidebar edge.
  static const double sidebarSectionIcon = 16;

  /// Conversation header height (section 6.4).
  static const double conversationHeader = 48;

  /// Thread side panel width (section 6.5, Threads).
  static const double threadPanel = 300;

  /// Below this width the chat area shows an open thread in place of the
  /// channel, as Slack does in a narrow window.
  static const double threadSideBySide = 700;

  /// Unread badge height (sections 6.2 and 6.3).
  static const double badge = 18;
}

/// The type scale from `docs/STYLE_GUIDE.md` section 2. Colours are applied
/// by the caller with `copyWith(color: ...)`.
abstract final class AppTextStyles {
  static const TextStyle _base = TextStyle(
    fontFamily: FontFamily.lato,
    letterSpacing: 0,
  );

  static final TextStyle titleDialog = _base.copyWith(
    fontSize: 22,
    fontWeight: FontWeight.w900,
    height: 28 / 22,
  );
  static final TextStyle titleView = _base.copyWith(
    fontSize: 18,
    fontWeight: FontWeight.w900,
    height: 24 / 18,
  );
  static final TextStyle titleSection = _base.copyWith(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    height: 22 / 15,
  );
  static final TextStyle body = _base.copyWith(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 22 / 15,
  );
  static final TextStyle bodyStrong = _base.copyWith(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    height: 22 / 15,
  );
  static final TextStyle secondary = _base.copyWith(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 18 / 13,
  );
  static final TextStyle secondaryStrong = _base.copyWith(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    height: 18 / 13,
  );
  static final TextStyle meta = _base.copyWith(
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 16 / 12,
  );
  static final TextStyle badge = _base.copyWith(
    fontSize: 12,
    fontWeight: FontWeight.w700,
    height: 16 / 12,
  );
  static final TextStyle rail = _base.copyWith(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    height: 14 / 11,
  );
}
