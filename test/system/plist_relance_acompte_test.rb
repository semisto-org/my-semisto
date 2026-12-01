require "application_system_test_case"

# #1077 — LE GESTE « RELANCER L'ACOMPTE », dans un vrai navigateur. Le banc mesure
# ce que l'intégration ne peut pas voir : que le bouton EXISTE là où la coordination
# le cherche (dans le panneau d'encaissement de la ligne, pas au fond d'une fiche),
# qu'il n'apparaît QUE là où il peut agir, et qu'un clic réel envoie bien la relance.
class PlistRelanceAcompteTest < ApplicationSystemTestCase
  include ActionMailer::TestHelper

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @activity = @hub.projects.create!(name: "Focus sur mon jardin-forêt 03/2027", kind: "academy",
                                      academy_status: "confirmed", max_participants: 8, creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Participation", price_cents: 98_000, deposit_cents: 20_000)).recordable

    @valère = inscrire("Valère", "Svensson")
    @valère.payments.create!(amount_cents: 10_000, status: "pending", kind: "deposit",
                             created_at: 43.days.ago, updated_at: 43.days.ago)
    @valère.update_columns(created_at: 43.days.ago, updated_at: 43.days.ago)

    jules = inscrire("Jules", "Hautecoeur")
    jules.payments.create!(amount_cents: 10_000, status: "paid", kind: "deposit", paid_at: Time.current)
  end

  test "la ligne date l'attente, et son panneau porte le geste de relance" do
    sign_in_as @user
    visit participant_list_path(@list)

    assert_selector "[data-testid=awaiting-deposit]", text: "depuis 43 jours"
    # Une seule ligne l'affiche : Jules a versé son acompte.
    assert_selector "[data-testid=awaiting-deposit]", count: 1
    assert_selector "[data-testid=seats-taken]", text: "1 place prise sur 8"
    assert_selector "[data-testid=seats-awaiting]", text: "1 en attente d'acompte"

    # Le panneau d'encaissement de la ligne de Valère — c'est là que vit le geste.
    ligne = ligne_de("Valère SVENSSON")
    within(ligne) { js_click("[data-testid=collect-toggle]") }
    assert ligne.has_selector?("[data-testid=remind-deposit]", visible: true, wait: ATTENTE_SERVEUR)

    capture("1077-plist-attente-acompte", "[data-testid=activity-subtitle]")

    assert_enqueued_emails 1 do
      within(ligne) { js_click("[data-testid=remind-deposit]") }
      assert_text "Relance envoyée à valere@example.com"
    end
  end

  test "aucun bouton de relance sur une inscription dont l'acompte est reçu" do
    sign_in_as @user
    visit participant_list_path(@list)

    ligne = ligne_de("Jules HAUTECOEUR")
    within(ligne) { js_click("[data-testid=collect-toggle]") }
    assert ligne.has_selector?("[data-testid=collect-toggle]")
    assert_not ligne.has_selector?("[data-testid=remind-deposit]", wait: 1),
      "un bouton qui ne peut rien faire est un piège"
  end

  private

  # Cadrage exact d'une section, en 2× — même patron que `academio_packs_test`.
  def capture(nom, selecteur)
    dossier = Rails.root.join("tmp/screenshots")
    FileUtils.mkdir_p(dossier)
    cadre = page.evaluate_script(<<~JS)
      (() => {
        window.scrollTo(0, 0)
        const s = document.querySelector('#{selecteur}')
        if (!s) return null
        const b = s.getBoundingClientRect()
        return { x: Math.max(0, Math.round(b.left + window.scrollX) - 12),
                 y: Math.max(0, Math.round(b.top + window.scrollY) - 12),
                 width: Math.round(b.width) + 24, height: Math.round(b.height) + 24 }
      })()
    JS
    return if cadre.nil?

    image = page.driver.browser.execute_cdp("Page.captureScreenshot",
      format: "png", captureBeyondViewport: true, clip: cadre.merge("scale" => 2))
    chemin = dossier.join("#{nom}.png")
    File.binwrite(chemin, Base64.decode64(image["data"]))
    puts "SHOT #{nom} : #{chemin}"
  end

  def ligne_de(nom)
    all("[data-testid=participant-row]").find { |row| row.text.include?(nom) } or
      raise "ligne introuvable pour #{nom}"
  end

  def inscrire(first, last)
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last,
                                    email: "#{first.parameterize}@example.com")
    participant = Participant.new(contact: contact, participant_category: @cat, status: "registered", source: "form")
    Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                       recordable: participant, title: contact.display_name)
    participant
  end
end
