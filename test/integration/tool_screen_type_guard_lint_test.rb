require "test_helper"

# #479 — l'écran d'un outil borne sa recherche au type qu'il attend :
# `/schedules/<id d'un Todoset>` rendait un calendrier intitulé « To-dos » —
# une page plausible mais fausse, avec des liens (iCal, abonnement) construits
# sur un non-calendrier. La voie unique est `visible_recording!(type, id)`
# (ApplicationController) ; cette probe REFUSE tout `visible_recordings.find`
# nu hors des contrôleurs de la spine, polymorphes par conception, déclarés
# un à un ci-dessous avec leur raison.
#
# Détection structurelle (le source, commentaires exclus), sur le modèle des
# lints-cliquets du projet : un contrôleur ajouté demain est lu demain.
class ToolScreenTypeGuardLintTest < ActiveSupport::TestCase
  # Chemins relatifs à app/controllers. L'API (`api/`) est hors périmètre
  # déclaré : son RecordingsController polymorphe EST l'invariant
  # d'auto-complétude de l'ISA.
  POLYMORPHES_DECLARES = {
    "recordings_controller.rb"    => "spine — archive/corbeille/move/copy agissent sur tout recordable",
    "comments_controller.rb"      => "spine — commenter est hérité par tout recordable",
    "bookmarks_controller.rb"     => "geste spine — marquer n'importe quel recording",
    "boosts_controller.rb"        => "geste spine — booster n'importe quel recording",
    "subscriptions_controller.rb" => "geste spine — s'abonner à n'importe quel recording",
    "my_tasks_controller.rb"      => "geste spine — épingler à Up Next (toggle, aucun écran rendu)"
  }.freeze

  # #1170 (ISC-1071) — DEUX SCOPES, UNE MÊME QUESTION. La résolution d'un
  # recording passe désormais par `visible_recordings` (les listes) OU par
  # `openable_recordings` (l'ouverture d'un élément, élargie à tout projet du hub
  # depuis le 2026-09-09). Le lint porte sur la FORME de la résolution — « ce
  # contrôleur résout-il un id sans borner son type ? » — et non sur le nom du
  # scope : il lit les deux, sans quoi les cinq contrôleurs polymorphes déclarés
  # se seraient présentés comme des déclarations mortes.
  MOTIF = /(?:visible|openable)_recordings\s*\.\s*find(_by!?)?\s*\(/

  test "toute résolution de recording hors spine passe par visible_recording!(type, id)" do
    coupables = []
    Dir.glob(Rails.root.join("app/controllers/**/*.rb")).sort.each do |f|
      rel = Pathname(f).relative_path_from(Rails.root.join("app/controllers")).to_s
      next if rel.start_with?("api/")
      next if POLYMORPHES_DECLARES.key?(rel)
      code = File.read(f).lines.reject { |l| l.strip.start_with?("#") }.join
      coupables << rel if code.match?(MOTIF)
    end

    assert_empty coupables, <<~MSG
      #{coupables.size} contrôleur(s) résolvent un recording SANS borner son type (#479) —
      passe par visible_recording!(type, id), ou déclare le contrôleur dans
      POLYMORPHES_DECLARES avec sa raison si l'id désigne tout recordable par conception :
      #{coupables.join("\n")}
    MSG
  end

  test "aucune déclaration polymorphe morte — une exception qui ne couvre plus rien se raye" do
    mortes = POLYMORPHES_DECLARES.keys.reject do |rel|
      f = Rails.root.join("app/controllers", rel)
      File.exist?(f) && File.read(f).lines.reject { |l| l.strip.start_with?("#") }.join.match?(MOTIF)
    end
    assert_empty mortes, "déclaration(s) sans motif correspondant — à retirer : #{mortes.join(', ')}"
  end
end
