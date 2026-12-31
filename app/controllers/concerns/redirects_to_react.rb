# La page v1 d'une action redirige vers son écran React (table `ReactRedirect`).
# À appeler APRÈS la garde et la recherche de l'élément : voir `ReactRedirect`.
#
# Rend vrai quand la redirection est partie, faux quand elle n'est pas possible
# (voir `possible_react_redirect?`) : l'action continue alors et sert sa page v1.
# D'où la forme `return if redirects_to_react(...)`.
module RedirectsToReact
  extend ActiveSupport::Concern

  private

  def redirects_to_react(id: nil, **retained)
    return false unless possible_react_redirect?

    # Un formulaire v1 gardé finit par `redirect_to index/show` avec un message
    # (flash) : cette page-ci redirige à son tour, et sans `keep` le message serait
    # jeté avant d'atteindre l'écran React (qui le lit dans la page de l'app).
    flash.keep
    redirect_to ReactRedirect.chemin("#{controller_path}##{action_name}", params, id: id, **retained)
    true
  end

  # Une page v1 d'un RECORDING d'un projet (lien cloud, colonne, rétrospective, transfert,
  # colline d'un todoset) : son écran React existe quand `LinkV2` le dit (l'outil est
  # allumé et offert par le hub), et jamais pour une session Academy, dont les écrans
  # React sont clés par la session. Sinon la page v1 reste servie (le lien React
  # répondrait 404). Le projet est celui du recording, jamais celui de la requête.
  def redirects_recording_to_react(recording, **retained)
    return redirects_collective_item(recording) if recording.bucket.is_a?(Library)

    return false if recording.bucket&.kind == "academy" || LinkV2.app_path(recording).nil?
    # Rétrospectives : `LinkV2` ne regarde pas l'outil, mais l'écran React répond 404 quand il est
    # éteint (ou masqué par le hub) : la page v1 reste alors servie.
    return false unless LinkV2.tool_shown?(recording)

    redirects_to_react(id: recording.id, project: recording.bucket_id, **retained)
  end

  # Un élément hors projet (messages, tâches et dossiers du collectif, seau `Library`) : ni outil ni
  # session Academy, et la table `ReactRedirect` ne connaît que des chemins de projet. `LinkV2` dit l'écran.
  def redirects_collective_item(recording)
    path = LinkV2.app_url_path(recording)
    return false unless path && possible_react_redirect?

    flash.keep
    redirect_to path
    true
  end

  # Une page v1 d'un OUTIL de projet (la racine d'un outil, une liste, une tâche, un composeur) : même chose que
  # `redirects_recording_to_react`, avec les exceptions de la page d'un projet (`projects#show`) : `?ancienne=1` (que lisent les
  # sondes des lentilles et les bancs de la barre permanente) et un cadre Turbo (la modale d'un composeur v1 :
  # une redirection y chargerait l'app React dans le cadre).
  def redirects_tool_to_react(recording, **retained)
    return false if params[:ancienne].present? || turbo_frame_request?

    redirects_recording_to_react(recording, **retained)
  end

  # La page v1 d'un coffre (sa racine ou un dossier) : les exceptions de `redirects_tool_to_react` ET la garde du
  # coffre (`vault_recording_readable_in_react?`). `?ancienne=1` la garde servie (sondes, bancs).
  def redirects_vault_to_react(recording, **retained)
    return false if params[:ancienne].present? || turbo_frame_request?

    redirects_vault_recording_to_react(recording, **retained)
  end

  # Un élément du coffre « Docs & fichiers » (document, dossier) : l'écran React ne lit que ce qui
  # remonte, hors corbeille, jusqu'à la racine d'un coffre visible du projet (`ProjectVaults`) ;
  # le reste y répondrait 404, d'où la page v1 gardée. Même garde de session Academy et d'outil que
  # `redirects_recording_to_react`.
  def redirects_vault_recording_to_react(recording, **retained)
    return false unless vault_recording_readable_in_react?(recording)

    redirects_recording_to_react(recording, **retained)
  end

  # Le prédicat de la règle ci-dessus, partagé avec « Modifier » (`DocumentsController#edit`) : hors
  # corbeille, dans un projet ordinaire (jamais une session Academy), rattaché à un coffre visible
  # (`ProjectVaults#rattache?`) et dont l'outil est affiché. Faux : l'écran React répondrait 404.
  def vault_recording_readable_in_react?(recording)
    return recording.status != "trashed" if recording.bucket.is_a?(Library) # hors projet : `redirects_collective_item`
    return false if recording.status == "trashed" || !recording.bucket.is_a?(Project) || recording.bucket.kind == "academy"
    return false if recording.bucket.is_template? # un gabarit n'a pas d'écran React (404)
    return false unless ProjectVaults.new(recording.bucket, current_hub).attached?(recording)

    LinkV2.tool_shown?(recording)
  end

  # Un écran transverse du hub (Tout, Rapports, Mes tâches, Mon activité, Boosts, Signets, Mes heures) : l'écran
  # React remplace la page v1, qui reste servie sur `?ancienne=1` (les bancs qui lisent la page v1 connectée, les sondes
  # des lentilles). Une prise d'identité d'équipe redirige aussi : `start_impersonation!` a basculé la session, l'app
  # s'ouvre donc bien au nom de la cible, avec son bandeau (`BandeauPriseIdentite`). Seul le portail, où l'admin garde
  # SA session, reste en v1 (`MySemisto::BaseController#possible_react_redirect?`). À appeler
  # APRÈS la garde du hub et la lecture des paramètres bornés (`retenus`).
  def redirects_hub_screen_to_react(id: nil, **retained)
    return false if params[:ancienne].present?

    redirects_to_react(id: id, **retained)
  end

  # Par défaut, toute page v1 peut renvoyer vers l'app. Un contrôleur dont l'hôte
  # ne sert pas l'app (le portail sur son adresse dédiée) le redéfinit.
  def possible_react_redirect? = true
end
