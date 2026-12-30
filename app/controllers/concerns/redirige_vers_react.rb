# La page v1 d'une action redirige vers son écran React (table `RedirectionReact`).
# À appeler APRÈS la garde et la recherche de l'élément : voir `RedirectionReact`.
#
# Rend vrai quand la redirection est partie, faux quand elle n'est pas possible
# (voir `redirection_react_possible?`) : l'action continue alors et sert sa page v1.
# D'où la forme `return if redirige_vers_react(...)`.
module RedirigeVersReact
  extend ActiveSupport::Concern

  private

  def redirige_vers_react(id: nil, **retained)
    return false unless redirection_react_possible?

    # Un formulaire v1 gardé finit par `redirect_to index/show` avec un message
    # (flash) : cette page-ci redirige à son tour, et sans `keep` le message serait
    # jeté avant d'atteindre l'écran React (qui le lit dans la page de l'app).
    flash.keep
    redirect_to RedirectionReact.chemin("#{controller_path}##{action_name}", params, id: id, **retained)
    true
  end

  # Une page v1 d'un RECORDING d'un projet (lien cloud, colonne, rétrospective, transfert,
  # colline d'un todoset) : son écran React existe quand `LienV2` le dit (l'outil est
  # allumé et offert par le hub), et jamais pour une session Academy, dont les écrans
  # React sont clés par la session. Sinon la page v1 reste servie (le lien React
  # répondrait 404). Le projet est celui du recording, jamais celui de la requête.
  def redirige_recording_vers_react(recording, **retained)
    return redirige_element_du_collectif(recording) if recording.bucket.is_a?(Library)

    return false if recording.bucket&.kind == "academy" || LienV2.app_path(recording).nil?
    # Rétrospectives : `LienV2` ne regarde pas l'outil, mais l'écran React répond 404 quand il est
    # éteint (ou masqué par le hub) : la page v1 reste alors servie.
    return false unless LienV2.outil_affiche?(recording)

    redirige_vers_react(id: recording.id, project: recording.bucket_id, **retained)
  end

  # Un élément hors projet (messages, tâches et dossiers du collectif, seau `Library`) : ni outil ni
  # session Academy, et la table `RedirectionReact` ne connaît que des chemins de projet. `LienV2` dit l'écran.
  def redirige_element_du_collectif(recording)
    path = LienV2.app_url_path(recording)
    return false unless path && redirection_react_possible?

    flash.keep
    redirect_to path
    true
  end

  # Une page v1 d'un OUTIL de projet (la racine d'un outil, une liste, une tâche, un composeur) : même chose que
  # `redirige_recording_vers_react`, avec les exceptions de la page d'un projet (`projects#show`) : `?ancienne=1` (que lisent les
  # sondes des lentilles et les bancs de la barre permanente) et un cadre Turbo (la modale d'un composeur v1 :
  # une redirection y chargerait l'app React dans le cadre).
  def redirige_outil_vers_react(recording, **retained)
    return false if params[:ancienne].present? || turbo_frame_request?

    redirige_recording_vers_react(recording, **retained)
  end

  # La page v1 d'un coffre (sa racine ou un dossier) : les exceptions de `redirige_outil_vers_react` ET la garde du
  # coffre (`recording_du_coffre_lisible_en_react?`). `?ancienne=1` la garde servie (sondes, bancs).
  def redirige_coffre_vers_react(recording, **retained)
    return false if params[:ancienne].present? || turbo_frame_request?

    redirige_recording_du_coffre_vers_react(recording, **retained)
  end

  # Un élément du coffre « Docs & fichiers » (document, dossier) : l'écran React ne lit que ce qui
  # remonte, hors corbeille, jusqu'à la racine d'un coffre visible du projet (`CoffresDuProjet`) ;
  # le reste y répondrait 404, d'où la page v1 gardée. Même garde de session Academy et d'outil que
  # `redirige_recording_vers_react`.
  def redirige_recording_du_coffre_vers_react(recording, **retained)
    return false unless recording_du_coffre_lisible_en_react?(recording)

    redirige_recording_vers_react(recording, **retained)
  end

  # Le prédicat de la règle ci-dessus, partagé avec « Modifier » (`DocumentsController#edit`) : hors
  # corbeille, dans un projet ordinaire (jamais une session Academy), rattaché à un coffre visible
  # (`CoffresDuProjet#rattache?`) et dont l'outil est affiché. Faux : l'écran React répondrait 404.
  def recording_du_coffre_lisible_en_react?(recording)
    return recording.status != "trashed" if recording.bucket.is_a?(Library) # hors projet : `redirige_element_du_collectif`
    return false if recording.status == "trashed" || !recording.bucket.is_a?(Project) || recording.bucket.kind == "academy"
    return false if recording.bucket.is_template? # un gabarit n'a pas d'écran React (404)
    return false unless CoffresDuProjet.new(recording.bucket, current_hub).rattache?(recording)

    LienV2.outil_affiche?(recording)
  end

  # Un écran transverse du hub (Tout, Rapports, Mes tâches, Mon activité, Boosts, Signets, Mes heures) : l'écran
  # React remplace la page v1, qui reste servie sur `?ancienne=1` (les bancs qui lisent la page v1 connectée, les sondes
  # des lentilles). Une prise d'identité d'équipe redirige aussi : `start_impersonation!` a basculé la session, l'app
  # s'ouvre donc bien au nom de la cible, avec son bandeau (`BandeauPriseIdentite`). Seul le portail, où l'admin garde
  # SA session, reste en v1 (`MySemisto::BaseController#redirection_react_possible?`). À appeler
  # APRÈS la garde du hub et la lecture des paramètres bornés (`retenus`).
  def redirige_ecran_du_hub_vers_react(id: nil, **retained)
    return false if params[:ancienne].present?

    redirige_vers_react(id: id, **retained)
  end

  # Par défaut, toute page v1 peut renvoyer vers l'app. Un contrôleur dont l'hôte
  # ne sert pas l'app (le portail sur son adresse dédiée) le redéfinit.
  def redirection_react_possible? = true
end
