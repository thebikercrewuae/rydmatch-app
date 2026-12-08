import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sizer/sizer.dart';
import 'package:share_plus/share_plus.dart';

class EmptyStateWidget extends StatelessWidget {
  final VoidCallback onExpandRadius;
  final VoidCallback? onBrowseEvents;

  const EmptyStateWidget({
    super.key,
    required this.onExpandRadius,
    this.onBrowseEvents,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8.w),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Illustration
            Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 32.w,
                  height: 32.w,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.colorScheme.primary.withValues(alpha: 0.07),
                  ),
                ),
                Container(
                  width: 22.w,
                  height: 22.w,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                  ),
                ),
                Icon(
                  Icons.route_rounded,
                  color: theme.colorScheme.primary.withValues(alpha: 0.45),
                  size: 52,
                ),
              ],
            ),
            SizedBox(height: 3.h),
            Text(
              'No riders nearby',
              style: GoogleFonts.manrope(
                fontSize: 16.sp,
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              'Expand your search radius, invite friends,\nor discover events near you.',
              style: GoogleFonts.manrope(
                fontSize: 11.sp,
                fontWeight: FontWeight.w400,
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 3.h),
            // Expand Radius button
            ElevatedButton.icon(
              onPressed: onExpandRadius,
              icon: const Icon(Icons.expand, size: 18),
              label: Text(
                'Expand Radius',
                style: GoogleFonts.manrope(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
              ),
            ),
            SizedBox(height: 1.5.h),
            // Invite Friends button
            OutlinedButton.icon(
              onPressed: () {
                SharePlus.instance.share(
                  ShareParams(
                    text: 'Join me on RydMatch - the motorcycle community app. Discover riders, join group rides, and find events near you!\n\nApp Store: https://apps.apple.com/us/app/rydmatch/id6784371001\nGoogle Play: https://play.google.com/store/apps/details?id=com.rydmatch.app',
                    subject: 'Join me on RydMatch',
                  ),
                );
              },
              icon: const Icon(Icons.person_add_rounded, size: 18),
              label: Text(
                'Invite Riders',
                style: GoogleFonts.manrope(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.primary,
                side: BorderSide(color: theme.colorScheme.primary.withValues(alpha: 0.4)),
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.0)),
              ),
            ),
            if (onBrowseEvents != null) ...[
              SizedBox(height: 1.5.h),
              // Browse Events button
              TextButton.icon(
                onPressed: onBrowseEvents,
                icon: const Icon(Icons.event_rounded, size: 18),
                label: Text(
                  'Browse Events Near You',
                  style: GoogleFonts.manrope(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: isDark ? Colors.white70 : Colors.black54,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}