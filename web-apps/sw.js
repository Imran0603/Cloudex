/* CloudeX Web Push Service Worker (Messages, Calls & Cloud Alerts) */
self.addEventListener('push', (event) => {
  let payload = { title: 'CloudeX', body: 'New notification', url: '/cloudhat/' };
  try {
    if (event.data) {
      const parsed = event.data.json();
      payload = {
        title: parsed.title || parsed.notification?.title || parsed.data?.senderName || 'CloudeX',
        body: parsed.body || parsed.notification?.body || parsed.data?.body || 'New message',
        url: parsed.url || parsed.data?.url || (parsed.data?.type === 'call_incoming' ? '/cloudhat/' : '/cloudex/'),
        tag: parsed.tag || parsed.data?.threadId || 'cloudex-push',
      };
    }
  } catch (_) {
    if (event.data) payload.body = event.data.text();
  }

  event.waitUntil(
    self.registration.showNotification(payload.title, {
      body: payload.body,
      icon: '/shared/app_icon.png',
      badge: '/shared/app_icon.png',
      tag: payload.tag,
      renotify: true,
      data: { url: payload.url },
    })
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const targetUrl = event.notification.data?.url || '/cloudhat/';
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((winList) => {
      for (const client of winList) {
        if ('focus' in client) return client.focus();
      }
      if (clients.openWindow) return clients.openWindow(targetUrl);
    })
  );
});
