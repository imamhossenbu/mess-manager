import 'package:go_router/go_router.dart';

import 'features/auth/auth_screens.dart';
import 'features/gate/gate_screens.dart';
import 'features/mess/home_screen.dart';
import 'features/mess/mess_setup_screen.dart';
import 'features/session/session_controller.dart';

const _authRoutes = {'/login', '/signup', '/verify', '/forgot', '/reset'};
const _gateRoutes = {'/splash', '/maintenance', '/update'};

/// Pure redirect rule, kept separate so it can be unit tested.
String? redirectFor({
  required String location,
  required GateStatus gate,
  required bool signedIn,
  required bool membershipLoaded,
  required bool membershipError,
  required bool hasMess,
  bool messBlocked = false,
}) {
  String? go(String to) => location == to ? null : to;

  if (gate == GateStatus.loading) return go('/splash');
  if (gate == GateStatus.maintenance) return go('/maintenance');
  if (gate == GateStatus.forceUpdate) return go('/update');
  if (!signedIn) return _authRoutes.contains(location) ? null : '/login';
  if (!membershipLoaded || membershipError) return go('/splash');
  if (!hasMess) return go('/setup');
  if (messBlocked) return go('/blocked');
  if (_authRoutes.contains(location) || _gateRoutes.contains(location) || location == '/setup' || location == '/blocked') {
    return '/home';
  }
  return null;
}

GoRouter buildRouter(SessionController s) => GoRouter(
      initialLocation: '/splash',
      refreshListenable: s,
      redirect: (context, state) {
        if (s.holdRedirect) return null;
        return redirectFor(
          location: state.matchedLocation,
          gate: s.gate,
          signedIn: s.session != null,
          membershipLoaded: s.membershipLoaded,
          membershipError: s.membershipError != null,
          hasMess: s.membership != null,
          messBlocked: s.membership?.isBlocked ?? false,
        );
      },
      routes: [
        GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
        GoRoute(path: '/maintenance', builder: (_, _) => const MaintenanceScreen()),
        GoRoute(path: '/blocked', builder: (_, _) => const MessBlockedScreen()),
        GoRoute(path: '/update', builder: (_, _) => const ForceUpdateScreen()),
        GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
        GoRoute(path: '/signup', builder: (_, _) => const SignupScreen()),
        GoRoute(
          path: '/verify',
          builder: (_, st) => VerifyOtpScreen(email: st.uri.queryParameters['email'] ?? ''),
        ),
        GoRoute(path: '/forgot', builder: (_, _) => const ForgotPasswordScreen()),
        GoRoute(
          path: '/reset',
          builder: (_, st) => ResetPasswordScreen(email: st.uri.queryParameters['email'] ?? ''),
        ),
        GoRoute(path: '/setup', builder: (_, _) => const MessSetupScreen()),
        GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
      ],
    );
