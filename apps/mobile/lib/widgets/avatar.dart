import 'package:flutter/material.dart';

/// A person's photo, or the first letter of their name on [color] when there is none
/// (or it fails to load).
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.name, this.url, required this.radius, required this.color});
  final String name;
  final String? url;
  final double radius;
  final Color color;

  String get _initial => name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();

  @override
  Widget build(BuildContext context) {
    final letter = Text(
      _initial,
      style: TextStyle(color: Colors.white, fontSize: radius * .75, fontWeight: FontWeight.w600),
    );
    final u = url;
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: u == null || u.isEmpty
          ? letter
          : ClipOval(
              child: Image.network(
                u,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => letter,
              ),
            ),
    );
  }
}
