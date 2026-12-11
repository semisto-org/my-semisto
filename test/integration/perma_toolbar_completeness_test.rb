require "test_helper"

# Probe de complétude de la BARRE PERMANENTE (leur `.perma-toolbar`, relevée le
# 2026-08-01 sur les douze écrans du Basecamp de Michael — cf.
# Reference/Basecamp/SHELL-PARITY.md).
#
# Chez eux, cette barre est sur CHAQUE écran : le fil des ancêtres à gauche,
# « Bookmark » et le ··· à droite. C'est ce qui rend les gestes prévisibles —
# on ne cherche jamais où est « archiver », il est toujours au même endroit.
#
# Chez nous, ces mêmes gestes vivaient au fil du contenu, à un endroit différent
# par écran : le ··· en bas sous les commentaires du document, en haut à droite
# de la carte, absent de la tâche. Une barre partagée ne suffit pas à empêcher
# ça de revenir : il faut que l'écran qui l'oublie ROUGISSE. D'où cette probe,
# qui refuse tout recordable à page dédiée non classé.
class PermaToolbarCompletenessTest < ActionDispatch::IntegrationTest
  # Écrans qui portent la barre aujourd'hui.
  WITH_TOOLBAR = %w[
    BuilderRequest
    Card CardColumn CardTable CloudLink Document HillChartSnapshot Inbox
    InboxForward Message MessageBoard Palette ParticipantList Concept
    Todo Todolist Todoset Upload Vault
    RetrospectiveBoard Retrospective
  ].freeze

  # Écrans qui ne la portent PAS ENCORE — dette, avec sa raison. Vide : les 22
  # types à page dédiée la portent. Une entrée ici doit dire pourquoi.
  PENDING = {
    # 2026-12 : la fiche d'un événement et d'une réunion vit dans l'app React ;
    # `GET /schedule_entries/:id` y redirige, sans vue propre.
    "ScheduleEntry" => "adresse v1 qui redirige vers l'app React, sans vue propre",
    # 2026-12 — le chat n'a plus d'écran : `GET /campfires/:id` redirige vers la
    # Messagerie (`/app/messagerie/canal/:id`), sans vue propre.
    "Campfire" => "route de redirection vers la Messagerie, sans vue propre",
    # V1.x T3 (D7) — `GET /quotes/:id` REDIRIGE (aucune vue à lui) : la barre
    # est portée par la fiche du devis, sous son design.
    "Quote" => "route canonique de redirection, sans vue propre : la barre vit sur la fiche sous son design",
    # 2026-10-24 — le Playbook a une mise en page de LECTURE (sommaire à gauche,
    # fil d'Ariane, colonne étroite), sans barre de projet : il vit dans le QG
    # mais ne se présente pas comme un outil de projet.
    "PlaybookChapter" => "mise en page de lecture du Playbook (sommaire + fil d'Ariane), sans barre de projet",
    "PlaybookPage" => "mise en page de lecture du Playbook (sommaire + fil d'Ariane), sans barre de projet",
    # 2026-10-27 — un post-it n'a pas de vue : sa route redirige vers sa rétro.
    # 2026-10-29 — le calendrier de projet n'est plus un écran : sa route
    # renvoie au calendrier du hub, filtré sur le projet.
    "Schedule" => "route de redirection vers le calendrier du hub filtré sur le projet, sans vue propre",
    # Nettoyage v1 : outil caché sans écran React, leur adresse mène au projet en
    # React (`/app/projets/:id`) ; les gabarits v1 sont supprimés.
    "Question" => "adresse v1 qui redirige vers le projet en React, sans vue propre",
    "Questionnaire" => "adresse v1 qui redirige vers le projet en React, sans vue propre",
    "RetroNote" => "route de redirection vers sa rétrospective (ancre du post-it), sans vue propre : la barre vit sur la rétro"
  }.freeze

  # ISC-1136 — les vues d'un recordable ne vivent pas toujours dans
  # `app/views/<type>s` : une LENTILLE range les siennes sous son namespace. La
  # table dit où regarder ; sans elle, la probe conclurait « pas de barre » pour
  # un écran qui la porte.
  VIEW_DIRS = { "BuilderRequest" => "builder/requests" }.freeze

  def view_sources_for(type)
    dir = Rails.root.join("app/views", VIEW_DIRS.fetch(type) { type.underscore.pluralize })
    return [] unless Dir.exist?(dir)
    Dir.glob(dir.join("*.erb")).map { |f| File.read(f) }
  end

  def declares_toolbar?(type) = view_sources_for(type).any? { |src| src.include?("perma_toolbar") }

  test "tout recordable à page dédiée est classé : barre montée, ou dette avec sa raison" do
    orphelins = EverythingHelper::DEEP_LINKED_TYPES.keys - (WITH_TOOLBAR + PENDING.keys)

    assert_empty orphelins,
      "recordables non classés : #{orphelins.join(', ')} — dis si leur page porte la barre " \
      "permanente (WITH_TOOLBAR) ou pourquoi pas encore (PENDING)."
  end

  test "les écrans déclarés équipés le sont vraiment" do
    manquants = WITH_TOOLBAR.reject { |type| declares_toolbar?(type) }

    assert_empty manquants,
      "déclarés équipés mais leur vue n'appelle pas `perma_toolbar` : #{manquants.join(', ')}"
  end

  test "une dette réglée sort de la liste des dettes" do
    # Filet inverse : sans lui, la liste des dettes devient du décor — on monte
    # la barre sur un écran et son entrée « à faire » y reste pour toujours.
    migres = PENDING.keys.select { |type| declares_toolbar?(type) }

    assert_empty migres,
      "ces écrans portent désormais la barre : reclasse-les en WITH_TOOLBAR (#{migres.join(', ')})"
  end

  test "chaque dette porte une raison écrite" do
    muettes = PENDING.reject { |_type, reason| reason.to_s.strip.length > 10 }
    assert_empty muettes.keys,
      "une dette sans raison est un oubli déguisé : #{muettes.keys.join(', ')}"
  end

  # ── Deuxième axe : les écrans qui ne sont PAS des recordables ─────────────
  #
  # La probe ci-dessus ne connaît que les types de la spine. Elle n'a donc rien
  # dit quand j'ai écrit deux écrans d'Adminland avec un « ← Adminland » posé
  # dans le CONTENU — le défaut exact que la barre permanente a été écrite pour
  # régler, réintroduit par son auteur. Chez eux, un écran d'Adminland enfant
  # porte bien une `.perma-toolbar` collante avec le seul ancêtre « Adminland ».
  #
  # Règle : un écran QUI A UN PARENT porte la barre. Les racines (l'accueil,
  # l'index d'Adminland) n'en ont pas — il n'y a rien au-dessus d'elles.
  # #875 — ces écrans ont DESCENDU dans les Paramètres du hub le 2026-08-27. Le
  # test les suit : la règle qu'il défend (« un écran qui a un parent porte la
  # barre ») ne dépend pas du namespace où l'écran vit.
  ADMINLAND_CHILDREN = %w[
    hub_settings/reassignments/new
    hub_settings/finance_categories/index
  ].freeze

  test "chaque écran d'Adminland enfant porte la barre permanente" do
    sans_barre = ADMINLAND_CHILDREN.reject do |vue|
      Rails.root.join("app/views", "#{vue}.html.erb").read.include?("perma_toolbar")
    end

    assert_empty sans_barre,
      "ces écrans ont un parent mais pas la barre : #{sans_barre.join(', ')} — " \
      "un lien de retour posé dans le contenu s'en va au premier défilement"
  end

  # Et le filet : plus aucun « ← » de retour écrit à la main dans ces écrans.
  # C'est la forme que prenait la dette, et elle reviendrait sans ça.
  test "aucun retour bricolé dans le contenu d'un écran d'Adminland" do
    fautifs = ADMINLAND_CHILDREN.select do |vue|
      Rails.root.join("app/views", "#{vue}.html.erb").read.match?(/link_to\s+"←/)
    end

    assert_empty fautifs,
      "retour écrit à la main au lieu de la barre : #{fautifs.join(', ')}"
  end

  # La barre se rend vraiment, et remonte bien à son parent — qui est désormais
  # les Paramètres du hub (#875), là où ces écrans vivent.
  test "la barre d'un écran descendu remonte aux Paramètres du hub" do
    user = users(:one)
    hub = hubs(:wallonie)
    sign_in_as user
    post switch_hub_path(hub)
    Membership.find_by(user: user, hub: hub).update!(role: "admin")

    # La corbeille, la réassignation et les modèles mènent à leur écran React : on ne prouve la barre que
    # sur les écrans descendus encore servis par la v1 (le gabarit et la barre sont ceux de tous).
    [ hub_settings_finance_categories_path(ancienne: 1) ].each do |chemin|
      get chemin
      assert_response :success, chemin

      assert_select "[data-testid=perma-toolbar]", 1, "#{chemin} : pas de barre permanente"
      assert_select "[data-testid=perma-crumbs] a[href=?]", hub_settings_root_path, 1,
        "#{chemin} : la barre ne remonte pas aux Paramètres du hub"
    end
  end
end
