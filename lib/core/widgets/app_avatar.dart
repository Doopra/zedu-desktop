import 'package:zedu/core/core.dart';

/// A rounded-square avatar sized to the style guide (`docs/STYLE_GUIDE.md`
/// section 4): 36 px uses radius 8, 24 px uses 6 and 20 px uses 4. Shows
/// [imageUrl] when it loads, otherwise [initials] on [color].
class AppAvatar extends StatelessWidget {
  const AppAvatar({
    super.key,
    required this.size,
    required this.initials,
    this.imageUrl,
    this.color,
    this.initialsStyle,
  });

  final double size;
  final String initials;
  final String? imageUrl;

  /// Fill behind the initials. Defaults to the palette's primary colour.
  final Color? color;
  final TextStyle? initialsStyle;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final url = imageUrl;
    final fallback = Center(
      child: Text(
        initials,
        maxLines: 1,
        style:
            initialsStyle ??
            TextStyle(
              fontFamily: FontFamily.lato,
              color: colors.onPrimary,
              fontWeight: FontWeight.w700,
              fontSize: size * 0.4,
              height: 1,
            ),
      ),
    );

    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: color ?? colors.primary,
        borderRadius: BorderRadius.circular(AppRadii.avatar(size)),
      ),
      child: url == null || url.isEmpty
          ? fallback
          : Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}
