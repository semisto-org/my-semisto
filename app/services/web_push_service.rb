# Sends a Web Push notification to all of a user's subscriptions.
# Graceful no-op until VAPID keys + the `web-push` gem are configured
# (mirrors how NovaBrain degrades without a Claude key).
class WebPushService
  def self.configured?
    vapid_keys.present? && defined?(WebPush)
  end

  def self.vapid_keys
    public_key = ENV["VAPID_PUBLIC_KEY"].presence
    private_key = ENV["VAPID_PRIVATE_KEY"].presence
    return nil unless public_key && private_key
    { public_key: public_key, private_key: private_key }
  end

  def self.deliver(user:, title:, body:, path: "/")
    return :not_configured unless configured?

    user.push_subscriptions.find_each do |sub|
      WebPush.payload_send(
        message: { title: title, body: body, path: path }.to_json,
        endpoint: sub.endpoint,
        p256dh: sub.p256dh_key, auth: sub.auth_key,
        vapid: vapid_keys.merge(subject: "mailto:hello@semisto.org")
      )
    rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription => e
      # 410/404 : le service de push dit que cet abonnement n'existe plus
      # (navigateur désinstallé, permission retirée, abonnement renouvelé). Le
      # garder, c'est payer un aller-retour mort à chaque notification, pour
      # toujours. Le navigateur encore vivant renvoie le sien au prochain
      # montage de la page (`push_controller#resync`).
      Rails.logger.info("WebPush subscription ##{sub.id} gone (#{e.class.name.demodulize}), removed")
      sub.destroy
    rescue => e
      Rails.logger.warn("WebPush failed for ##{sub.id}: #{e.message}")
    end
    :sent
  end
end
