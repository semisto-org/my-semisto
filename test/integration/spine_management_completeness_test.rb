require "test_helper"

# Probe de complétude du ••• de gestion (ISC-160/172, Basecamp art. 1133).
#
# Le bloc « remonter · copier le lien · journal · prévenus · déplacer · archiver ·
# corbeille » était recopié écran par écran, avec une variante par écran. Recopié,
# un manque est indiscernable d'un écran qui n'en aurait pas besoin : c'est ce qui
# a laissé l'ÉVÉNEMENT sans aucune de ces actions, et la TÂCHE sans le moindre •••.
#
# Cette probe refuse tout recordable non classé. Livrer un outil oblige donc à
# dire si sa page porte la gestion — et à écrire pourquoi quand elle ne la porte
# pas. Elle lit le SOURCE des vues : c'est le seul endroit où la réponse est vraie.
class SpineManagementCompletenessTest < ActionDispatch::IntegrationTest
  # Un OUTIL n'est pas un item. Sa page est la vitrine de son contenu ; on ne
  # l'archive pas depuis elle-même mais depuis les réglages du projet, où vit la
  # décision « ce projet utilise-t-il cet outil ? ».
  TOOL_ROOTS = %w[
    Campfire CardTable Inbox MessageBoard Palette ParticipantList Concept
    Questionnaire Schedule Todoset Vault RetrospectiveBoard
  ].freeze

  # Items dont la page porte le bloc partagé.
  MANAGED = %w[BuilderRequest Card CloudLink Document InboxForward Message Retrospective ScheduleEntry Todo Todolist Upload].freeze

  # Items qui ne le portent PAS, et pourquoi. Ce sont des décisions, pas des
  # dettes : chacune dit ce qui tient lieu de gestion pour ce type.
  NOT_MANAGED = {
    "CardColumn" => "une colonne s'archive depuis son tableau, où vit la décision « cette colonne sert-elle encore ? » (ISC-363) ; sa page est une vue de contenu",
    "HillChartSnapshot" => "un instantané de courbe est un enregistrement historique : le mettre à la corbeille réécrirait l'histoire qu'il sert à garder",
    "Question" => "un check-in se gouverne par « Ne plus me poser cette question » / « Me la reposer », pas par archiver-corbeille",
    # 7b.4-V1 — les objets du canvas Concept n'ont pas de page propre : ils se
    # gèrent depuis le canvas (sélection → composition, corbeille par geste
    # d'éditeur, T2/T3). Leur spine (corbeille, activité, API) reste entière.
    "Patch" => "un patch se gère depuis le canvas Concept (sélection, composition, suppression) ; il n'a pas de page propre",
    "PatchItem" => "une ligne de composition se gère dans le panneau Composition du canvas ; elle n'a pas de page propre",
    # V1.x T3 (D7) — `GET /quotes/:id` n'est pas une page : c'est la porte
    # canonique (un seul argument) que l'activité et la recherche savent
    # construire, et elle REDIRIGE vers la fiche sous son design. La gestion
    # (corbeille, versions) vit sur cette fiche-là.
    "Quote" => "sa route canonique redirige vers la fiche du devis sous son design, où vivent la corbeille et les versions",
    "CanvasFeature" => "un élément de calque WASPA se gère sur le canvas ; il n'a pas de page propre",
    # 2026-10-24 — le Playbook a ses propres droits (admins, co-auteurs du
    # chapitre) : ses écrans d'édition portent « Supprimer », et la corbeille du
    # Playbook (admins) restaure. Le ••• générique offrirait des gestes
    # (archiver, déplacer, copier) qui n'y ont pas de sens.
    "PlaybookChapter" => "se gère depuis « Modifier le chapitre » (admins) : renommer, ordonner, co-auteurs, supprimer",
    "PlaybookPage" => "se gère depuis « Modifier la page » (admins et co-auteurs du chapitre) : supprimer y mène à la corbeille du Playbook",
    # 2026-10-27 — un post-it de rétro se retire d'un clic sur sa rétro.
    "RetroNote" => "un post-it se retire d'un clic (×) sur sa rétrospective, vers la corbeille ; il n'a pas de page propre"
  }.freeze

  # Dettes réelles — vides aujourd'hui. Une entrée ici doit porter sa raison.
  PENDING = {}.freeze

  # ISC-1136 — voir `PermaToolbarCompletenessTest::VIEW_DIRS` : une lentille
  # range ses vues sous son namespace, pas sous `app/views/<type>s`.
  VIEW_DIRS = { "BuilderRequest" => "builder/requests" }.freeze

  def view_sources_for(type)
    dir = Rails.root.join("app/views", VIEW_DIRS.fetch(type) { type.underscore.pluralize })
    return [] unless Dir.exist?(dir)
    Dir.glob(dir.join("*.erb")).map { |f| File.read(f) }
  end

  # Depuis que la barre permanente existe, un écran peut monter la gestion de deux
  # façons : en rendant le partial lui-même (l'événement, qui l'insère dans un ···
  # plus riche), ou en passant `management:` à la barre, qui le monte pour lui.
  # Les deux comptent — c'est le même bloc au même endroit à l'écran.
  def manages?(type)
    view_sources_for(type).any? do |src|
      src.include?("shared/recording_management") || src.include?("management:")
    end
  end

  test "tout recordable à page dédiée est classé : outil, géré, ou en attente avec sa raison" do
    classes = TOOL_ROOTS + MANAGED + NOT_MANAGED.keys + PENDING.keys
    orphelins = EverythingHelper::DEEP_LINKED_TYPES.keys - classes

    assert_empty orphelins,
      "recordables non classés : #{orphelins.join(', ')} — dis si leur page porte le ••• de " \
      "gestion (MANAGED), si c'est un outil (TOOL_ROOTS), pourquoi elle ne le porte pas " \
      "(NOT_MANAGED), ou pourquoi pas encore (PENDING)."
  end

  test "les types déclarés gérés le sont vraiment" do
    manquants = MANAGED.reject { |type| manages?(type) }

    assert_empty manquants,
      "déclarés gérés mais leur vue ne rend pas shared/recording_management : #{manquants.join(', ')}"
  end

  test "les types déclarés en attente ne le sont plus une fois migrés" do
    # Filet inverse : quand on migre un écran, on doit le sortir de PENDING —
    # sinon la liste des dettes devient du décor.
    migres = (PENDING.keys + NOT_MANAGED.keys).select { |type| manages?(type) }

    assert_empty migres,
      "ces types portent désormais la gestion : reclasse-les en MANAGED (#{migres.join(', ')})"
  end

  test "chaque exception et chaque dette porte une raison écrite" do
    muettes = NOT_MANAGED.merge(PENDING).reject { |_type, reason| reason.to_s.strip.length > 10 }
    assert_empty muettes.keys,
      "une exception sans raison est un oubli déguisé : #{muettes.keys.join(', ')}"
  end
end
