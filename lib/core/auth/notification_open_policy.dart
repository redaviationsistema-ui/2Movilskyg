bool shouldWaitForNotificationAuthentication({
  required bool isBootstrapping,
  required bool isAuthenticated,
}) => isBootstrapping || !isAuthenticated;

bool canOpenClientNotification({
  required bool isAuthenticated,
  required bool isClient,
}) => isAuthenticated && isClient;
