# ISC-239/240 (#131) : LES GESTES DE LA PRISE D'IDENTITÉ, côté serveur.
#
# Sortis du concern `Authentication` tels quels (mêmes noms, même code) pour que
# l'app React les rejoue par l'API (`Api::V1::Network::ImpersonationsController`,
# `Api::V1::ImpersonationsController`) sans recopier la bascule des cookies :
# démarrer et quitter restent une écriture unique, sur le serveur, comme en v1.
# Le refus d'empiler (#892) vit ici parce que c'est le seul passage obligé.
module ImpersonationGestures
  extend ActiveSupport::Concern
  include MySemistoSessionCookies

  private

  # Démarre une impersonation : journalise, bascule la session active vers
  # l'utilisateur cible tout en gardant identifiable la session superadmin
  # d'origine (cookie `impersonator_session_id`).
  # #892 : jamais depuis une impersonation. La garde d'interface ne suffit pas :
  # elle regarde `Current.user`, qui EST la cible pendant une session : un
  # superadmin qui impersonne un autre superadmin pourrait donc repartir de là et
  # empiler. Le journal deviendrait illisible (qui a fait quoi, sous quelle
  # identité ?) et la sortie ne saurait plus à quelle session revenir.
  #
  # Posée ICI et non dans le contrôleur : c'est le seul passage obligé.
  ImpersonationEmpilee = Class.new(StandardError)

  def start_impersonation!(target, hub)
    raise ImpersonationEmpilee if Current.impersonation

    imp = ImpersonationSession.create!(
      superadmin: Current.user, target_user: target, hub: hub, started_at: Time.current
    )
    # ISC-1364 : on repart toujours du bandeau DÉPLIÉ (au cas où une clé
    # traînerait dans la session du superadmin).
    session.delete(:impersonation_banner_collapsed)
    cookies.signed.permanent[:impersonator_session_id] = cookie_options(Current.session.id)
    cookies.signed.permanent[:impersonation_id] = cookie_options(imp.id)

    target_session = target.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip)
    cookies.signed.permanent[:session_id] = cookie_options(target_session.id)

    Current.session = target_session
    Current.impersonation = imp
    session[:hub_id] = hub.id # l'impersoné démarre dans le hub concerné
    imp
  end

  # Sortie explicite : pose `ended_at`, détruit la session impersonée et
  # restaure la session superadmin d'origine. Robuste : si cette dernière a
  # disparu, on déconnecte proprement plutôt que de rester coincé.
  def stop_impersonation!
    imp = Current.impersonation
    return false unless imp

    imp.stop!
    Current.session&.destroy # détruit la session impersonée

    # ISC-1364 : l'état du bandeau meurt avec la prise d'identité.
    session.delete(:impersonation_banner_collapsed)
    restore_id = cookies.signed[:impersonator_session_id]
    original = Session.find_by(id: restore_id) if restore_id
    clear_impersonation_cookies
    # Le pont d'une prise d'identité depuis Terranova a pu poser la session du
    # portail (`my_semisto_session` + `my_semisto_impersonation`) : elle meurt aussi.
    sign_out_member
    Current.impersonation = nil

    if original
      cookies.signed.permanent[:session_id] = cookie_options(original.id)
      Current.session = original
      session[:hub_id] = nil # on repart de la sélection de hub du superadmin
      true
    else
      cookies.delete(:session_id)
      Current.session = nil
      false
    end
  end

  def clear_impersonation_cookies
    cookies.delete(:impersonation_id)
    cookies.delete(:impersonator_session_id)
  end

  def cookie_options(value)
    { value: value, httponly: true, same_site: :lax }
  end
end
