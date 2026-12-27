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
    # 2026-12-16 — un compte de l'app, ou un membre de l'ASBL sans compte
    # (une seule porte pour tout le monde) : les deux reçoivent un code.
    user = LoginCode.owner_for_email(address)
    issued = LoginCode.issue_for(user, sent_to: address) if user
    if issued.nil? # inconnu, IA, ou plafond atteint : rien ne part
      journaliser_code_retenu(user, address)
      return
    end

    LoginCodesMailer.sign_in(user, token: issued.token, code: issued.code, to: address).deliver_now
  end

  private

  # Journal des emails (2026-10-27) : la demande d'une personne CONNUE qui
  # n'a rien reçu se lit dans l'admin du hub. Une adresse inconnue de l'app ne
  # laisse rien (elle n'appartient à aucun hub), une IA non plus.
  #   - un compte humain sous plafond atteint      → rate_limited
  #   - pas de compte, membre SANS accès à son espace → no_account (un membre
  #     avec accès reçoit son code, comme un compte)
  def journaliser_code_retenu(user, address)
    reason =
      if user
        "rate_limited" if LoginCode.eligible?(user)
      elsif Member.find_by_any_email(address)
        "no_account" # membre sans compte NI accès à son espace membre
      end
    EmailDelivery.record_skipped!(kind: "LoginCodesMailer#sign_in", recipient: address, reason: reason) if reason
  end
end
