require "application_system_test_case"

# #883 (B) — le panneau de pointage, AU NAVIGATEUR.
#
# « Le panneau reste ouvert » est un état d'interface : l'oracle est la PRÉSENCE
# du panneau, pas l'URL. Et la confirmation est le cœur du sujet — la ligne était
# déjà créée avant #883, c'est le retour qui manquait.
class MyBarTimesheetTraySystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @user.update!(full_name: "Michael Brasseur")
    @projet = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle",
                              creator: @user, time_tracking_enabled: true)
    @projet.project_memberships.find_or_create_by!(user: @user)
  end

  test "pointer depuis le panneau : il confirme, et il reste ouvert" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR
    # Le panneau ne porte QUE le formulaire.
    assert_no_selector "[data-testid=tray-row]"
    assert_no_selector "[data-testid=tray-empty]"
    capture_ecran("883-panneau-timesheets")

    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    js_fill "timesheet[hours]", "2.5"
    js_submit "[data-testid=tray-timesheet-submit]"

    # LA CONFIRMATION — c'est elle qui manquait.
    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR,
                    text: I18n.t("ui.tray_timesheet_saved")
    # …ET le panneau est toujours ouvert : on peut pointer une seconde ligne
    # sans le rouvrir. L'oracle est le panneau, pas l'URL.
    assert_selector "[data-testid=tray-timesheet-form]"
    assert_equal 1, Timesheet.where(user: @user).count
    capture_ecran("883-confirmation")

    # Une SECONDE saisie part du même panneau, sans rien rouvrir.
    # Le formulaire est reparti VIERGE, invite comprise : on rechoisit.
    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    js_fill "timesheet[hours]", "1"
    js_submit "[data-testid=tray-timesheet-submit]"
    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR
    assert_equal 2, Timesheet.where(user: @user).count
  end

  # Le panneau est ANCRÉ à la barre du bas : `screenshot_fullpage` redimensionne
  # la fenêtre à la hauteur du document, ce qui le referme. On capture donc tel
  # quel, à la taille courante.
  def capture_ecran(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{name}-desktop.png").to_s)
  end

  test "un refus se voit aussi — il ne disparaît pas en silence" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR

    # Un refus SERVEUR, pas une validation de navigateur : le suivi du temps est
    # coupé sur le projet APRÈS l'ouverture du panneau. C'est le cas que le
    # contrôleur commente — « un formulaire ouvert AVANT l'archivage porterait
    # encore son id » — et le seul qui prouve vraiment que le refus se DIT.
    # Un SECOND projet pointable reste : sans lui, le panneau n'aurait plus de
    # formulaire à rendre, et le test ne prouverait plus que le refus se voit
    # AVEC de quoi corriger sa saisie.
    other = Project.create!(hub: @hub, name: "Pépinière", kind: "circle",
                            creator: @user, time_tracking_enabled: true)
    other.project_memberships.find_or_create_by!(user: @user)
    @projet.update!(time_tracking_enabled: false)
    # Le projet se choisit dans un DOM rendu AVANT la coupure : c'est bien
    # le serveur qui refuse, pas la liste qui l'aurait déjà retiré.
    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    js_fill "timesheet[hours]", "2"
    js_submit "[data-testid=tray-timesheet-submit]"

    assert_selector "[data-testid=tray-timesheet-error]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=tray-timesheet-saved]",
                       visible: :all
    assert_selector "[data-testid=tray-timesheet-form]", visible: true
    assert_equal 0, Timesheet.where(user: @user).count
  end
end
