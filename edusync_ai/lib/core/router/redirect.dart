String? appRedirect({
  required bool isLoggedIn,
  required String currentLocation,
}) {
  const loginRoute = '/login';
  const homeRoute = '/home';

  if (!isLoggedIn && currentLocation != loginRoute) {
    return loginRoute;
  }

  if (isLoggedIn && currentLocation == loginRoute) {
    return homeRoute;
  }

  return null;
}