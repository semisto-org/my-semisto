# Preview all emails at http://localhost:3000/rails/mailers/digest_mailer
class DigestMailerPreview < ActionMailer::Preview
  # #803 — le résumé quotidien. `day:` force la journée résumée : sans lui, la
  # prévisualisation dépendrait de ce qui s'est passé hier sur la base locale, et
  # tomberait à vide un lundi matin. On prend le dernier jour qui a bougé.
  #
  # Preview at http://localhost:3000/rails/mailers/digest_mailer/daily
  def daily
    user = User.where(kind: "human").joins(:memberships).first || User.take
    DigestMailer.daily(user, day: dernier_jour_actif(user) || Date.current)
  end

  private

  def dernier_jour_actif(user)
    hub = user.hubs.first
    return nil unless hub

    Event.visible_to(user, hub).order(created_at: :desc).limit(1).pick(:created_at)&.to_date
  end
end
