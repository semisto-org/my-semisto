require "application_system_test_case"

# Phase 6b (parité Academy, inc. 6) — backlog d'idées d'activités. Capture.
class AcademioIdeasTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @hub.idea_notes.create!(title: "Stage vannerie sauvage", category: "Stage",
      content: "2 jours en automne pour tresser paniers et clôtures vivantes.", tags: %w[vannerie automne débutant])
    @hub.idea_notes.create!(title: "Visite d'un jardin-forêt mature", category: "Visite",
      content: "Sortie d'une journée chez un pionnier de la région.", tags: %w[visite inspiration])
    @hub.idea_notes.create!(title: "Cycle greffe fruitière", category: "Cycle", tags: %w[greffe fruitiers])
  end

  test "the ideas backlog lists idea cards and a create form" do
    sign_in_as @user
    # 2026-10-28 — le Carnet redevient un onglet, « Idées ».
    visit academio_activities_path
    find("[data-testid=academio-tab-ideas]").click
    assert_current_path academio_ideas_path
    assert_selector "[data-testid=idea-card]", count: 3
    # Formulaire replié derrière son disclosure (#696) — révélation déterministe :
    # depuis que l'ouverture grandit en hauteur (grid-template-rows, motion/
    # panneaux.css) au lieu de basculer `hidden`, on reproduit `disclosure#open`.
    page.execute_script(<<~JS)
      const panel = document.querySelector('.tn-acc-panel')
      panel.closest('[data-controller~=disclosure]').setAttribute('data-disclosure-open-value', 'true')
      panel.inert = false
    JS
    assert_selector "[data-testid=idea-new-form]"
    assert_text "vannerie"
    screenshot_responsive("academio-ideas")
  end

  # Retour terrain du 2026-10-05 (Michael) : « En faire une activité » ouvre une
  # modale ; rien n'est créé avant la confirmation, et le nom se corrige.
  test "promouvoir passe par une modale qui confirme et nomme l'activité" do
    sign_in_as @user
    visit academio_ideas_path
    carte = find("[data-testid=idea-card]", text: "Cycle greffe fruitière")

    assert_no_difference -> { TrainingType.count } do
      carte.find("[data-testid=idea-promote]").click
      assert_selector "dialog[data-testid=idea-promote-modal][open]"
      within("dialog[open]") { click_on I18n.t("ui.annuler") }
      assert_no_selector "dialog[data-testid=idea-promote-modal][open]"
    end

    carte.find("[data-testid=idea-promote]").click
    within("dialog[open]") do
      assert_field I18n.t("academio.ideas.promote_name"), with: "Cycle greffe fruitière"
      fill_in I18n.t("academio.ideas.promote_name"), with: "Greffe fruitière — printemps"
      click_on I18n.t("academio.ideas.promote_submit")
    end
    assert_text I18n.t("flash.idea_notes.promoted", name: "Greffe fruitière — printemps")
    assert TrainingType.exists?(name: "Greffe fruitière — printemps")
  end

  # Preuve du piège nommé par le skill transitions-dev (fiche 21-accordion) :
  # un padding oublié sur la PISTE de grille (`.tn-acc-panel`) plutôt que sur
  # son intérieur (`.tn-acc-panel-inner`) laisse une bande résiduelle même
  # "fermé". `--force-prefers-reduced-motion` (application_system_test_case)
  # rend l'état final immédiat — pas d'attente à écrire, la mesure vaut pour
  # l'état stable des deux bouts de la transition.
  test "le panneau de création se referme complètement, sans bande résiduelle" do
    sign_in_as @user
    visit academio_ideas_path
    assert_selector "[data-testid=new-idea]"

    # `.tn-acc-panel` cible précisément CE panneau : `[data-disclosure-target=panel]`
    # seul matcherait aussi le menu « Réglages » de la nav (premier dans le DOM),
    # qui est un pop-over ancré — hors périmètre (cf. motion/panneaux.css).
    hauteur = -> { page.evaluate_script("document.querySelector('.tn-acc-panel').getBoundingClientRect().height") }

    assert_equal 0, hauteur.call, "replié par défaut, le panneau ne doit laisser aucune hauteur"

    # Ouverture/fermeture DÉTERMINISTES (même patron que les autres tests de ce
    # fichier) : le clic sur le disclosure se perd en headless (commentaire
    # historique #696) — on reproduit donc `disclosure#open`/`#close` en JS
    # plutôt que de cliquer, ce qui teste exactement le même CSS/état que le
    # vrai geste sans hériter de la flakiness du clic simulé.
    # Cible `.tn-acc-panel` directement plutôt que de repasser par
    # `[data-controller~=disclosure] → querySelector` : ce dernier renverrait le
    # panneau du menu Réglages imbriqué (académio/_nav), rendu avant le mien
    # dans le DOM — même piège que dans academio_referentiels_test.rb.
    page.execute_script(<<~JS)
      const panel = document.querySelector('.tn-acc-panel')
      panel.closest('[data-controller~=disclosure]').setAttribute('data-disclosure-open-value', 'true')
      panel.inert = false
    JS
    ouvert = hauteur.call
    assert ouvert > 100, "le panneau doit s'ouvrir (mesuré #{ouvert}px)"

    page.execute_script(<<~JS)
      const panel = document.querySelector('.tn-acc-panel')
      panel.closest('[data-controller~=disclosure]').setAttribute('data-disclosure-open-value', 'false')
      panel.inert = true
    JS
    assert_equal 0, hauteur.call, "refermé, le panneau doit revenir à zéro pixel — pas de résidu de padding sur la piste"
  end

  # 2026-10-07 (Michael) — retrouver une note : la recherche filtre en tapant,
  # un tag de carte filtre d'un clic, « Réinitialiser » rend tout le carnet.
  test "retrouver une idée : recherche en direct, filtre par tag, réinitialiser" do
    sign_in_as @user
    visit academio_ideas_path
    assert_selector "[data-testid=idea-card]", count: 3

    find("[data-testid=ideas-q]").fill_in(with: "tresser")
    assert_selector "[data-testid=idea-card]", count: 1, text: "Stage vannerie sauvage"
    assert_selector "[data-testid=idea-title] mark", count: 0
    assert_selector "[data-testid=idea-card] mark", text: "tresser"
    assert_current_path(/q=tresser/)
    screenshot_responsive("academio-ideas-recherche")

    click_on I18n.t("ui.contacts_clear_filters")
    assert_current_path academio_ideas_path
    # Turbo montre d'abord l'instantané en cache : on attend la vraie page.
    assert_no_selector "html[data-turbo-preview]", visible: :all
    assert_selector "[data-testid=idea-card]", count: 3

    find("[data-testid=idea-tag]", text: "#greffe").click
    assert_selector "[data-testid=idea-card]", count: 1, text: "Cycle greffe fruitière"
    assert_current_path academio_ideas_path(tag: "greffe")
    assert_equal "greffe", find("[data-testid=ideas-tag]").value
  end
end
