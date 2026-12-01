require "application_system_test_case"

# #1076 — LE BANDEAU DE L'OUTIL FORMATION, MESURÉ DANS UN VRAI NAVIGATEUR, sur le
# jeu de données de « Focus sur mon jardin-forêt 03/2027 ». Le test d'intégration
# prouve les montants ; celui-ci prouve que l'écran les PORTE — et il en garde la
# capture pour la PR, parce qu'un chiffre juste mal placé reste un défaut.
class PlistPackDuoSummaryTest < ApplicationSystemTestCase
  PRIX = 98_000
  DUO  = 170_000

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @activity = @hub.projects.create!(name: "Focus sur mon jardin-forêt 03/2027", kind: "academy",
                                      academy_status: "confirmed", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording

    @cat = compose(ParticipantCategory.new(label: "Participation à la semaine « Focus »",
                                           price_cents: PRIX, deposit_cents: 20_000), "Participation")
    @pack = compose(TrainingPack.new(name: "Pack duo", price_cents: DUO, deposit_cents: 40_000), "Pack duo")
    @pack.recordable.training_pack_items.create!(participant_category: @cat.recordable, quantity: 2)

    jules = inscrire("Jules", "Hautecoeur")
    jules.payments.create!(amount_cents: 10_000, status: "paid", kind: "deposit", paid_at: Time.current)
    inscrire("Valère", "Svensson")
    patricia = inscrire("Patricia", "Fischbach", pack_seat: true)
    patricia.registration_packs.create!(training_pack: @pack.recordable, quantity: 1)
    patricia.payments.create!(amount_cents: DUO, status: "paid", kind: "full", paid_at: Time.current)
    inscrire("Octave", "Maesens", companion_of: patricia)
    inscrire("Cécile", "Wenders")
  end

  test "le bandeau porte 1 800 € sur 4 640 €, 2 840 € de reste, et nomme les deux cas" do
    sign_in_as @user
    visit participant_list_path(@list)

    assert_selector "[data-testid=plist-summary]"
    assert_selector "[data-testid=summary-collected]", text: /1\s*800,00/
    assert_text "sur 4 640,00 € attendus"
    assert_selector "[data-testid=summary-outstanding]", text: /2\s*840,00/
    assert_selector "[data-testid=activity-outstanding]", text: "1 acompte reçu · 2 sans paiement"

    # La ligne d'Octave ne demande plus d'argent : elle nomme qui a payé sa place.
    assert_selector "[data-testid=payment-state]", text: "Couvert par le pack de Patricia Fischbach"
    assert_selector "[data-testid=pack-selection]", count: 1

    capture("1076-plist-resume-apres", "[data-testid=plist-summary]")
    capture("1076-plist-lignes-apres", "[data-testid=participants-section]") if page.has_selector?("[data-testid=participants-section]", wait: 0)
  end

  private

  def compose(recordable, title)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list, recordable: recordable, title: title)
  end

  def inscrire(first, last, pack_seat: false, companion_of: nil)
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last)
    participant = Participant.new(contact: contact, participant_category: @cat.recordable, status: "registered",
                                  source: "form", pack_seat: pack_seat, companion_of_participant: companion_of)
    Recording.compose!(bucket: @activity, creator: @user, parent: @list, recordable: participant, title: contact.display_name)
    participant
  end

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
end
