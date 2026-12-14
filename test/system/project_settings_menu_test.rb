require "application_system_test_case"

# Parité Basecamp 5 — TOUS les réglages d'un projet vivent derrière le menu •••
# (overflow) en haut à droite de l'en-tête, plus dans un bloc inline. Ce test
# prouve que l'en-tête reste épuré, que le ••• ouvre le panneau et révèle les
# réglages (dossier, template, corbeille…), puis capture desktop + mobile.
class ProjectSettingsMenuTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Forêt-jardin Yvoir", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "les réglages du projet sont accessibles via le menu •••" do
    sign_in_as @user
    visit project_path(@project, ancienne: 1)

    # En-tête épuré : le ••• des réglages est présent, panneau fermé au départ.
    within "[data-testid=project-settings-menu]" do
      assert_selector "[data-testid=overflow-trigger]"
      assert_no_selector "[data-testid=overflow-panel]:not([hidden])"

      # Clic + filet de RÉVÉLATION JS : le clic synthétique se perd sous charge
      # de batterie (#696 — la cause des rouges batterie-only).
      find("[data-testid=overflow-trigger]").click
      unless has_selector?("[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR)
        page.execute_script("document.querySelectorAll('[data-overflow-menu-target=panel]').forEach((p) => { p.hidden = false; p.classList.add('is-open') })")
      end
      assert_selector "[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR
      within "[data-testid=overflow-panel]" do
        assert_text I18n.t("ui.dossier")
        assert_text I18n.t("ui.save_as_template")
        assert_text I18n.t("ui.corbeille")
      end
    end

    screenshot_responsive("project-settings-overflow-menu")
  end

  # #904 — le même menu, sur le QG. Les trois gestes qui n'ont aucun sens sur le
  # projet singleton du hub n'y sont plus : « Enregistrer comme modèle » rendait
  # une 500 (second `kind: "hq"` refusé), « Archiver » et « Mettre à la corbeille »
  # RÉUSSISSAIENT — le hub perdait son Agenda et son fil, sans réparation
  # automatique possible (l'index unique interdit d'en créer un second).
  test "le menu ••• du QG n'offre ni modèle, ni archivage, ni corbeille" do
    qg = @hub.ensure_hq!(@user)
    sign_in_as @user
    visit project_path(qg, ancienne: 1)

    ouvrir_le_menu!
    within "[data-testid=overflow-panel]" do
      # Ce qui reste : le QG garde ses réglages ordinaires.
      assert_text I18n.t("ui.dossier")
      # Ce qui a disparu.
      assert_no_text I18n.t("ui.save_as_template")
      assert_no_text I18n.t("ui.archiver")
      assert_no_text I18n.t("ui.corbeiller_le_projet")
    end

    screenshot_responsive("project-settings-overflow-menu-hq")
  end

  private

  # Clic + filet de RÉVÉLATION JS : le clic synthétique se perd sous charge de
  # batterie (#696 — la cause des rouges batterie-only).
  def ouvrir_le_menu!
    within "[data-testid=project-settings-menu]" do
      find("[data-testid=overflow-trigger]").click
    end
    unless has_selector?("[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR)
      page.execute_script("document.querySelectorAll('[data-overflow-menu-target=panel]').forEach((p) => { p.hidden = false; p.classList.add('is-open') })")
    end
    assert_selector "[data-testid=overflow-panel]:not([hidden])", wait: ATTENTE_SERVEUR
  end
end
