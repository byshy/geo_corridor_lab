import 'package:flutter/material.dart';

/// Not blue, purple or orange: those are the device, the geofences placed by
/// hand, and being away from the routes.
const _colors = [
  Color(0xFF3949AB),
  Color(0xFFC2185B),
  Color(0xFF00796B),
  Color(0xFF6D4C41),
  Color(0xFF558B2F),
  Color(0xFF455A64),
];

Color routeColor(int index) => _colors[index % _colors.length];

/// The color of a route, with its number when it has one. Without it only a
/// ring, for a route that is not chosen.
class RouteBadge extends StatelessWidget {
  const RouteBadge(this.color, {this.number, this.size = 28, super.key});

  final int color;
  final int? number;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: number == null ? null : routeColor(color),
      border: Border.all(color: routeColor(color), width: 2),
    ),
    child: number == null
        ? null
        : Text(
            '$number',
            style: TextStyle(
              color: Colors.white,
              fontSize: size / 2,
              height: 1,
              fontWeight: FontWeight.bold,
            ),
          ),
  );
}
