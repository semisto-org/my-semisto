require "application_system_test_case"

# Academio — formulaire d'inscription publique. Rendu + capture PR.
class PublicInscriptionTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @activity = Project.create!(hub: @hub, name: "Initiation à la forêt-jardin", kind: "academy",
      description: "Une journée pour comprendre et concevoir un jardin-forêt comestible.",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    Recording.compose!(bucket: @activity, creator: @user, parent: list_rec,
      recordable: ParticipantCategory.new(label: "Tarif plein", price_cents: 12000, deposit_cents: 3000, position: 1))
    Recording.compose!(bucket: @activity, creator: @user, parent: list_rec,
      recordable: ParticipantCategory.new(label: "Tarif réduit", price_cents: 8000, deposit_cents: 2000, position: 2))
    @list_rec = list_rec
    @token = list_rec.recordable.ensure_registration_token!
  end

  test "le formulaire public d'inscription se rend et se soumet" do
    jour = Date.current + 30
    Recording.compose!(bucket: @activity, creator: @user,
      recordable: ScheduleEntry.new(starts_at: jour.in_time_zone.change(hour: 9), ends_at: jour.in_time_zone.change(hour: 17)))
    visit public_inscription_path(@token)
    assert_selector "[data-testid=inscription-form]"
    assert_text "Initiation à la forêt-jardin"
    assert_text "Tarif plein"
    # Rappel des sessions en tête + note téléphone + bloc contact.
    assert_selector "[data-testid=activity-sessions]", text: I18n.l(jour, format: "%-d %B %Y")
    assert_text I18n.t("public.inscription.phone_note")
    assert_selector "[data-testid=contact-block]", text: "formations@semisto.org"
    screenshot_fullpage("academio-inscription-publique")

    fill_in "participant[contact_name]", with: "Camille Dubois"
    fill_in "participant[email]", with: "camille@example.com"
    fill_in "participant[phone]", with: "0470 12 34 56"

    # Covoiturage : choisir « je cherche » révèle la localité de départ (JS).
    assert_no_selector "[data-testid=field-city]", visible: :visible
    find("[data-testid=carpooling] label", text: I18n.t("public.inscription.carpooling_seeking")).click
    fill_in "participant[departure_city]", with: "Yvoir"

    fill_in "participant[remarks]", with: "Allergie aux noix."
    find("input[name='participant[pricing]'][value='cat-#{ParticipantCategory.find_by(label: "Tarif plein").id}']", visible: :all).click

    # Modale CGV : s'ouvre au clic sur le lien, sans cocher la case.
    find("[data-testid=terms-link]").click
    assert_selector "[data-testid=terms-modal][open]", text: I18n.t("public.legal.terms.title")
    screenshot_responsive("academio-inscription-cgv-modale")
    find("[data-testid=terms-modal] button[aria-label=Fermer]").click
    check "participant[terms]"

    click_button I18n.t("public.inscription.submit")
    assert_selector "[data-testid=inscription-confirmation]"
    assert_text I18n.t("public.inscription.thanks_pending_title") # paiement encore dû

    participant = Participant.order(:created_at).last
    assert_equal "seeking", participant.carpooling
    assert_equal "Allergie aux noix.", participant.remarks
    assert participant.membership_opt_in
    assert_not_nil participant.terms_accepted_at
  end

  test "avec Stripe configuré : modes de paiement + bouton « Payer X € via … » dynamique" do
    stub_singleton(Stripe, :configured?, -> { true }) do
      visit public_inscription_path(@token)
      # Le premier tarif est présélectionné : montants et modes visibles d'emblée.
      assert_selector "[data-testid=payment-method]", visible: :visible
      assert_button "Payer 120,00 € via Bancontact →"
      # Les montants s'affichent directement sur « Paiement intégral » / « Acompte ».
      assert_selector "[data-testid=full-amount]", text: "120,00 €"
      assert_selector "[data-testid=deposit-amount]", text: "30,00 €"

      # Changer de mode et de type de paiement met le bouton à jour.
      find("[data-testid=payment-method] label", text: I18n.t("public.inscription.method_transfer")).click
      assert_button "Payer 120,00 € via Virement bancaire →"
      choose I18n.t("public.inscription.pay_deposit")
      assert_button "Payer 30,00 € via Virement bancaire →"
      assert_text I18n.t("public.inscription.stripe_note")
      screenshot_responsive("academio-inscription-paiement")
    end
  end

  test "pack Duo : réduction affichée, accompagnant·e révélé·e, 2 participants créés" do
    plein = ParticipantCategory.find_by(label: "Tarif plein")
    pack = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: TrainingPack.new(name: "Duo", price_cents: 20000, deposit_cents: 5000)).recordable
    pack.training_pack_items.create!(participant_category: plein, quantity: 2)

    visit public_inscription_path(@token)
    assert_selector "[data-testid=pack-discount]", text: "17"
    assert_text I18n.t("public.inscription.pack_seats", count: 2)

    # Les champs accompagnant·e n'apparaissent qu'en choisissant le pack.
    assert_no_selector "[data-testid=companion-name]", visible: :visible
    find("input[name='participant[pricing]'][value='pack-#{pack.id}']").click
    assert_selector "[data-testid=companion-name]", visible: :visible
    screenshot_responsive("academio-inscription-pack-duo")

    fill_in "participant[contact_name]", with: "Camille Dubois"
    fill_in "participant[email]", with: "camille@example.com"
    fill_in "participant[phone]", with: "0470 12 34 56"
    find("[data-testid=companion-name]").fill_in with: "Marie Dupont"
    check "participant[terms]"
    click_button I18n.t("public.inscription.submit")
    assert_selector "[data-testid=inscription-confirmation]"

    camille = Participant.joins(:contact).find_by(contacts: { first_name: "Camille" })
    marie = Participant.joins(:contact).find_by(contacts: { first_name: "Marie" })
    assert_not_nil camille
    assert_not_nil marie, "l'accompagnante du Duo est un vrai Participant"
    assert_equal plein.id, camille.participant_category_id
    assert_equal plein.id, marie.participant_category_id
    assert_equal 20000, camille.payments.last.amount_cents
  end

  test "un téléphone invalide bloque la soumission (validation JS)" do
    visit public_inscription_path(@token)
    fill_in "participant[contact_name]", with: "Bad Phone"
    fill_in "participant[email]", with: "bad@example.com"
    fill_in "participant[phone]", with: "1234"
    check "participant[terms]"
    click_button I18n.t("public.inscription.submit")
    # Toujours sur le formulaire : la validité personnalisée a bloqué l'envoi.
    assert_selector "[data-testid=inscription-form]"
    assert_no_selector "[data-testid=inscription-confirmation]"
  end
end
