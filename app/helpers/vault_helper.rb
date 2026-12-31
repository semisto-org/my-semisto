module VaultHelper
  # L'icône d'une ligne d'aperçu, par type. Une table plutôt qu'une cascade de
  # `if` : un type ajouté au coffre se voit ici, il ne retombe pas en silence
  # sur l'icône du document.
  APERCU_ICONS = {
    "Vault" => "folder", "Document" => "document", "Upload" => "paperclip", "CloudLink" => "external_link"
  }.freeze

  def vault_apercu_icon(recording) = APERCU_ICONS.fetch(recording.recordable_type, "document")

  # ── LE COFFRE RENDU DANS LA LENTILLE ACADEMY (2026-10-08) ────────────────
  # `Academio::DocumentsController` rend le coffre du projet Academy avec
  # l'écran de toujours (`vaults/_screen`) et pose `@coffre_lentille` (la racine
  # de ce coffre). Ces trois aides sont tout ce qui distingue les deux pages :
  # partout ailleurs, `@coffre_lentille` est nil et elles rendent exactement ce
  # que l'écran rendait avant — `vault_path`, aucun champ, aucun paramètre.

  # L'adresse d'un coffre (ou d'un de ses dossiers) À L'ÉCRAN COURANT.
  def coffre_path(vault, **opts)
    # `?ancienne=1` (la page v1 que lisent les sondes et les bancs) se propage à ses propres liens : sans lui, un clic
    # (dossier, tri, type, extension) quitterait la v1 pour l'écran React.
    return vault_path(vault, **opts.reverse_merge(ancienne: params[:ancienne].presence)) unless @coffre_lentille

    # La page v1 de la lentille n'est servie qu'en `?ancienne=1` (le reste mène à React) : elle le propage à ses liens.
    academio_documents_path(**opts.reverse_merge(ancienne: params[:ancienne].presence), **coffre_dossier_param(vault))
  end

  # `dossier=` dans la lentille quand on est descendu sous la racine ; rien sinon.
  # Sert aussi de champ caché au filtre (un GET jette la query de son `action`).
  def coffre_dossier_param(vault = @vault)
    return {} if @coffre_lentille.nil? || vault.id == @coffre_lentille.id

    { dossier: vault.id }
  end

  # Ce que portent les gestes du coffre pour revenir dans la lentille
  # (`ApplicationController#chemin_retour_coffre`).
  # La page v1 demandée en `?ancienne=1` (sondes, bancs) garde ses gestes dans la v1 : ils portent le paramètre, et
  # `chemin_retour_coffre` y ramène ; sans lui, chaque geste finirait sur l'écran React.
  def retour_coffre_param
    return { retour: "academio", **(params[:ancienne].present? ? { ancienne: 1 } : {}) } if @coffre_lentille

    params[:ancienne].present? ? { ancienne: 1 } : {}
  end

  def champ_retour_coffre
    fields = []
    fields << hidden_field_tag(:retour, "academio", id: nil) if @coffre_lentille
    fields << hidden_field_tag(:ancienne, 1, id: nil) if params[:ancienne].present?
    safe_join(fields) if fields.any?
  end

  # Les attributs de glisser d'une ligne du coffre.
  #
  # #1177 — `draggable` ne dépend PLUS du tri. Ranger un élément DANS un dossier
  # a du sens dans les quatre tris ; c'est le RÉORDONNANCEMENT qui appartient au
  # seul tri manuel, et c'est le contrôleur qui le sait (`manualValue`), pas
  # l'attribut. Auparavant, une carte traînable sous un tri par nom laissait
  # croire qu'on pouvait la ranger alors que le lâcher n'avait nulle part où
  # écrire l'ordre — ce n'est plus le cas : le lâcher a désormais une
  # destination.
  #
  # `actif` ne dit donc plus « tri manuel » mais « cette ligne est rendue DANS la
  # liste du coffre » : « La totale » réutilise les mêmes cartes sans contrôleur
  # autour, et une ligne traînable y serait un contrôle mort — même raison que
  # la case de lot retirée par #891.
  # ⚠ `actions:` — LES GESTES DE LA LIGNE PASSENT PAR ICI, TOUS.
  #
  # Un élément ne porte qu'UN `data-action` : quand une balise en écrit deux, le
  # parseur HTML garde le PREMIER et jette l'autre, sans un mot. La carte de
  # dossier écrivait le sien (`toggle->folder-expand#toggled`) juste après cet
  # appel — le glisser mangeait donc l'ouverture en place, silencieusement, et
  # seulement en tri manuel, le seul endroit où `draggable` était posé. Personne
  # ne l'avait vu parce que personne n'ouvre un dossier en tri manuel ; #1177,
  # en rendant toutes les lignes traînables, l'aurait rendu permanent.
  #
  # D'où ce paramètre : ce qu'une carte veut écouter en plus, elle le passe, et
  # il n'y a qu'un seul attribut à l'arrivée.
  GESTES_DU_GLISSER = "dragstart->vault-drag#start dragover->vault-drag#over " \
                      "drop->vault-drag#drop dragend->vault-drag#end".freeze

  def drag_attrs(recording, active, actions: nil)
    actions_list = [ actions, (GESTES_DU_GLISSER if active) ].compact_blank.join(" ")
    data = { action: actions_list.presence }
    data.merge!(vault_drag_target: "item", id: recording.id) if active

    tag.attributes(draggable: ("true" if active), data: data.compact)
  end
end
