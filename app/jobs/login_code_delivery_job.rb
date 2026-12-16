# ISC-1555/1556 — LE COMPTE SE CHERCHE ICI, ET LE SECRET Y NAÎT.
#
# Le contrôleur enfile ce job pour TOUTE adresse tapée, sans chercher le compte
# (relecture de sécurité, PR #1407) : la requête HTTP fait le même travail, donc
# prend le même temps, que le compte existe ou non. C'est ici qu'on regarde s'il
# y a quelqu'un à qui écrire — compte connu, humain, sous ses plafonds —, et
# rien ne part sinon.
#
# Le lien et le code sont tirés au moment d'écrire, rangés en empreinte, puis
# remis au mailer en `deliver_now` : aucun des deux ne transite par les
# arguments sérialisés d'un job (que Solid Queue garde en base après
# exécution), ni par un journal. Seule l'adresse y passe.
#
# Un envoi rejoué (échec SMTP, relance) tire une NOUVELLE paire et éteint la
# précédente : jamais deux codes vivants pour un même compte.
class LoginCodeDeliveryJob < ApplicationJob
  queue_as :default

  def perform(email_address)
    # 2026-10-21 — l'adresse principale OU une secondaire confirmée ; l'email
    # part à l'adresse TAPÉE, la boîte que la personne a sous la main.
    address = email_address.to_s.strip.downcase
    user = User.find_by_any_email(address)
    return envoyer_lien_membre(address) if user.nil? && membre_du_portail(address)

    issued = LoginCode.issue_for(user) if user
    if issued.nil? # inconnu, IA, ou plafond atteint : rien ne part
      journaliser_code_retenu(user, address)
      return
    end

    LoginCodesMailer.sign_in(user, token: issued.token, code: issued.code, to: address).deliver_now
  end

  private

  # 2026-12-16 (Florine, bénévole) — un membre de l'ASBL SANS compte de l'app
  # tape son adresse sur l'écran de connexion de l'app : avant, rien ne partait
  # (no_account) et l'écran lui disait d'attendre un code. Depuis la bascule,
  # c'est le seul écran de connexion qu'on lui montre : il reçoit donc son lien
  # My Semisto, le même que /my/login, avec les mêmes plafonds. L'écran ne
  # change pas (« Ouvre le lien, ou recopie ici le code ») : rien ne dit à un
  # inconnu si l'adresse est celle d'un membre.
  def membre_du_portail(address)
    member = Member.find_by_any_email(address)
    member if member&.portal_reachable?
  end

  def envoyer_lien_membre(address)
    if MySemisto::AuthThrottle.email_exceeded?(address)
      EmailDelivery.record_skipped!(kind: "MySemistoMailer#login_link", recipient: address, reason: "rate_limited")
    else
      MySemistoMailer.login_link(membre_du_portail(address), to: address).deliver_now
    end
  end

  # Journal des emails (2026-10-27) : la demande d'une personne CONNUE qui
  # n'a rien reçu se lit dans l'admin du hub. Une adresse inconnue de l'app ne
  # laisse rien (elle n'appartient à aucun hub), une IA non plus.
  #   - un compte humain sous plafond atteint      → rate_limited
  #   - pas de compte, membre SANS accès au portail → no_account (un membre
  #     avec accès reçoit son lien My Semisto, voir envoyer_lien_membre)
  def journaliser_code_retenu(user, address)
    reason =
      if user
        "rate_limited" if LoginCode.eligible?(user)
      elsif Member.find_by_any_email(address)
        "no_account"
      end
    EmailDelivery.record_skipped!(kind: "LoginCodesMailer#sign_in", recipient: address, reason: reason) if reason
  end
end
