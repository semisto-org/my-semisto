# Capture des envois Web Push sans toucher le réseau.
#
# Extrait de `CalmNotificationsTest` (ISC-44) au moment où les pings ont eu besoin
# du même outil (ISC-66) : deux canaux de notification, une seule façon de prouver
# qui a été poussé et qui ne l'a pas été.
module WebPushTestHelper
  # Remplace `WebPushService.deliver` le temps du bloc et renvoie le tableau des
  # kwargs capturés (`user:`, `title:`, `body:`, `path:`).
  def capturing_pushes
    pushes = []
    sc = WebPushService.singleton_class
    original = sc.instance_method(:deliver)
    sc.send(:define_method, :deliver) { |**kw| pushes << kw }
    yield pushes
    pushes
  ensure
    sc.send(:define_method, :deliver, original)
  end

  # Les destinataires poussés, dédoublonnés — la question posée dans presque tous
  # les tests est « qui a été interrompu ? », pas « combien d'appels ».
  def pushed_users(pushes) = pushes.map { |p| p[:user] }.uniq
end
