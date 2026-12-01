require "application_system_test_case"

# ISC-1570 — le parcours entier, au navigateur : un admin ouvre les Réglages du
# hub, trouve le type « Design Morning », y pose un lien externe et un lien
# interne, les réordonne — puis la fiche d'une réunion de ce type montre la
# section « Liens utiles » : l'externe part dans un nouvel onglet, l'interne
# navigue sur place. À 390 px, rien ne déborde.
#
# `TN_CAPTURES=1` dépose les captures de la PR dans tmp/screenshots.
class MeetingTypeLinksTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @admin.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @type = @hub.meeting_types.create!(name: "Design Morning", description: "Le mardi matin, au Design Lab")
    @project = Project.create!(hub: @hub, name: "Design Lab", kind: "circle", creator: @admin, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @admin).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @admin, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now.change(hour: 9),
                                                                  ends_at: 2.days.from_now.change(hour: 11),
                                                                  location: "Les 4 Sources", meeting_type: @type),
                                    title: "Design Morning — octobre")
  end

  def ajouter_lien!(libelle, adresse)
    within "[data-testid=meeting-type-link-new]" do
      js_fill "meeting_type_link[label]", libelle
      js_fill "meeting_type_link[url]", adresse
      js_submit "[data-testid=meeting-type-link-submit]"
    end
    assert_selector "[data-testid=meeting-type-link-admin-row] [data-testid=meeting-type-link]", text: libelle
  end

  def libelles_admin
    all("[data-testid=meeting-type-link-admin-row] [data-testid=meeting-type-link]").map { |n| n.text.squish.sub(/ \(s'ouvre.*\)\z/, "") }
  end

  def debordement
    page.evaluate_script("document.documentElement.scrollWidth - window.innerWidth")
  end

  # Capture l'ÉCRAN tel qu'on le voit, défilé jusqu'à l'élément (la fiche est
  # longue : la section n'est pas en haut). On défile puis on capture le seul
  # viewport — `captureBeyondViewport` agrandirait la page et poserait la barre
  # fixe du bas au milieu de l'image.
  def capturer_autour!(nom, selecteur, largeur:, hauteur:)
    return unless ENV["TN_CAPTURES"].present?

    page.execute_script("window.scrollTo(0, Math.max(0, document.querySelector(#{selecteur.to_json}).getBoundingClientRect().top + window.scrollY - 160))")
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    image = page.driver.browser.execute_cdp("Page.captureScreenshot", format: "png", captureBeyondViewport: false,
      clip: { "x" => 0, "y" => page.evaluate_script("window.scrollY"), "width" => largeur, "height" => hauteur, "scale" => 1 })
    File.binwrite(dir.join("#{nom}.png").to_s, Base64.decode64(image["data"]))
  end

  test "de l'admin du hub à la fiche de réunion" do
    sign_in_as @admin

    # La fiche d'abord : sans lien, pas de section.
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=event-meeting-type]", text: "Design Morning"
    assert_no_selector "[data-testid=meeting-type-links-section]"

    # Réglages du hub → tuile → type.
    visit hub_settings_root_path
    js_click "[data-testid=hub-settings-meeting-types-link]"
    assert_selector "h1", text: "Types de réunion"
    js_click "[data-testid=meeting-types-admin-row] a", text: "Design Morning"
    assert_selector "[data-testid=meeting-type-admin-title]", text: "Design Morning"
    assert_selector "[data-testid=meeting-type-links-admin-empty]"

    # Une adresse dangereuse est refusée, en français, sans perdre la saisie.
    within "[data-testid=meeting-type-link-new]" do
      js_fill "meeting_type_link[label]", "Piège"
      js_fill "meeting_type_link[url]", "javascript:alert(1)"
      js_submit "[data-testid=meeting-type-link-submit]"
      assert_selector "[data-testid=meeting-type-link-errors]", text: "doit commencer par http"
    end

    ajouter_lien!("Dossier partagé du Design Lab", "https://drive.google.com/drive/folders/design-lab")
    ajouter_lien!("Projet Design Lab", "/projects/#{@project.id}")
    assert_equal [ "Dossier partagé du Design Lab", "Projet Design Lab" ], libelles_admin

    # Réordonner : le lien interne monte en tête.
    js_click "[data-link-id='#{@type.links.find_by(label: "Projet Design Lab").id}'] [data-testid=meeting-type-link-up]"
    assert_selector "[data-testid=meeting-type-link-admin-row]:first-child [data-testid=meeting-type-link]", text: "Projet Design Lab"
    assert_equal [ "Projet Design Lab", "Dossier partagé du Design Lab" ], libelles_admin
    capturer_autour!("liens-utiles-admin-desktop", "[data-testid=meeting-type-admin-title]", largeur: 1440, hauteur: 900)

    # La fiche montre la section, dans l'ordre choisi.
    visit schedule_entry_path(@recording)
    within "[data-testid=meeting-type-links-section]" do
      assert_selector "h2", text: "LIENS UTILES"
      liens = all("[data-testid=meeting-type-link]")
      assert_equal 2, liens.size
      assert_equal "internal", liens[0]["data-link-kind"]
      assert_nil liens[0]["target"].presence
      assert_equal "external", liens[1]["data-link-kind"]
      assert_equal "_blank", liens[1]["target"]
      assert_equal "noopener noreferrer", liens[1]["rel"]
    end
    capturer_autour!("liens-utiles-fiche-desktop", "[data-testid=meeting-type-links-section]", largeur: 1440, hauteur: 900)

    # L'interne navigue sur place, dans le même onglet.
    fenetres = windows.size
    js_click "[data-testid=meeting-type-links-section] [data-link-kind=internal]"
    assert_current_path project_path(@project)
    assert_equal fenetres, windows.size, "aucun onglet ouvert pour un lien interne"
  end

  test "à 390 px, l'admin et la fiche tiennent dans l'écran" do
    @type.links.create!(label: "Dossier partagé du Design Lab — comptes rendus et plans de plantation", url: "https://drive.google.com/drive/folders/1a2b3c4d5e6f7g8h9i0j-un-identifiant-tres-long")
    @type.links.create!(label: "Projet Design Lab", url: "/projects/#{@project.id}")
    sign_in_as @admin

    en_mobile do
      visit hub_settings_meeting_type_path(@type)
      assert_selector "[data-testid=meeting-type-link-admin-row]", count: 2
      assert_operator debordement, :<=, 0, "l'écran des liens ne défile pas latéralement"
      capturer_autour!("liens-utiles-admin-mobile", "[data-testid=meeting-type-admin-title]", largeur: 390, hauteur: 844)

      visit schedule_entry_path(@recording)
      assert_selector "[data-testid=meeting-type-links-section] [data-testid=meeting-type-link]", count: 2
      assert_operator debordement, :<=, 0, "la fiche ne défile pas latéralement"
      largeur_section = page.evaluate_script("document.querySelector('[data-testid=meeting-type-links-section]').getBoundingClientRect().right")
      assert_operator largeur_section, :<=, 390, "la section ne sort pas de l'écran"
      capturer_autour!("liens-utiles-fiche-mobile", "[data-testid=meeting-type-links-section]", largeur: 390, hauteur: 844)
    end
  end

  # Retour Michael (2026-09-29) : PENDANT la réunion, les liens montent dans la
  # colonne de droite, sous les participants — et quittent la fiche de bas de
  # page. Un déplacement, jamais un doublon.
  test "réunion en cours : les liens utiles sont dans la colonne de droite, une seule fois" do
    @type.links.create!(label: "Tableau du Design Lab", url: "https://example.org/tableau")
    @recording.recordable.update_columns(meeting_started_at: 5.minutes.ago)
    sign_in_as @admin
    visit schedule_entry_path(@recording)

    assert_selector "[data-testid=meeting-notes-column] [data-testid=meeting-type-links-section]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=meeting-type-links-section]", count: 1
    assert_no_selector "[data-testid=meeting-below-fold] [data-testid=meeting-type-links-section]"
    within("[data-testid=meeting-notes-column]") { assert_link "Tableau du Design Lab" }
  end
end
