# Les cookies de la session du portail My Semisto, posés et purgés au même
# endroit. Le portail (`MySemisto::BaseController`) et le pont depuis Terranova
# (`MySemistoBridgesController`, refonte étape 2) ouvrent la même session : ils
# partagent donc les mêmes noms, la même durée et les mêmes options.
module MySemistoSessionCookies
  extend ActiveSupport::Concern

  SESSION_COOKIE       = :my_semisto_session
  # P.0 — marqueur signé « cette session est une impersonation admin » : elle
  # échappe au gate opt-in live (l'admin peut ouvrir le portail d'un membre OFF).
  IMPERSONATION_COOKIE = :my_semisto_impersonation
  SESSION_TTL          = 30.days

  private

  # Pose le cookie dédié (30 j, httponly, same_site lax) et fixe Current.member.
  # `impersonation:` marque la session comme prise d'identité admin (échappe au gate).
  def sign_in_member(member, impersonation: false)
    cookies.signed[SESSION_COOKIE] = {
      value:     member.id,
      expires:   SESSION_TTL.from_now,
      httponly:  true,
      same_site: :lax
    }
    if impersonation
      cookies.signed[IMPERSONATION_COOKIE] = {
        value:     "1",
        expires:   SESSION_TTL.from_now,
        httponly:  true,
        same_site: :lax
      }
    end
    Current.member = member
  end

  # 2026-12-16 — où atterrit un membre sans compte qui vient de se connecter
  # par la porte unique (mot de passe ou code) : son espace membre.
  def member_landing_path = "/my"

  # Supprime UNIQUEMENT les cookies du portail (jamais celui de l'app).
  def sign_out_member
    cookies.delete(SESSION_COOKIE)
    cookies.delete(IMPERSONATION_COOKIE)
    Current.member = nil
  end
end
