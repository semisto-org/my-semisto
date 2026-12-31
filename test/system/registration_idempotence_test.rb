require "application_system_test_case"

# #704 — parcours réel de la re-soumission : la personne lance un paiement, ne le
# mène pas à bout, revient au formulaire pour changer de moyen de paiement. Elle
# doit repartir de SON inscription (pas d'un doublon) et pouvoir choisir un autre
# mode. Rendu vérifié au navigateur + captures jointes à la PR.
class RegistrationIdempotenceSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @activity = Project.create!(hub: @hub, name: "Formation focus 2027", kind: "academy",
      description: "Deux jours pour concevoir sa forêt comestible.",
      registration_mode: "open", academy_status: "planned", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Tarif plein", price_cents: 12000, deposit_cents: 3000, position: 1)).recordable
    @token = @list_rec.recordable.ensure_registration_token!
  end

  def fill_and_submit
    js_fill "participant[contact_name]", "Patricia Fischbach"
    js_fill "participant[email]", "patricia@example.com"
    js_fill "participant[phone]", "0470 12 34 56"
    find("input[name='participant[pricing]'][value='cat-#{@cat.id}']", visible: :all).click
    check "participant[terms]"
    js_submit "[data-testid=registration-form] button[type=submit], [data-testid=registration-form] input[type=submit]"
  end

  test "re-soumettre le formulaire renvoie sur le paiement de son inscription, sans doublon" do
    visit public_registration_path(@token)
    fill_and_submit
    assert_selector "[data-testid=inscription-confirmation]"
    assert_equal 1, Participant.count

    # Elle revient au formulaire pour changer de moyen de paiement — le seul
    # geste que l'app lui offre pour ça.
    visit public_registration_path(@token)
    fill_and_submit

    # Elle atterrit sur SA page de paiement, avec le message qui l'explique et
    # les trois modes offerts. Aucune seconde inscription, aucun second paiement.
    assert_selector "[data-testid=payment-page]"
    assert_selector "[data-testid=flash]", text: I18n.t("public.inscription.already_registered_pay")
    assert_equal 1, Participant.count, "aucun doublon d'inscription"
    assert_equal 1, Payment.count, "aucun second appel de paiement"
    screenshot_fullpage("inscription-704-reprise-paiement")
  end

  test "inscription sans montant dû : le formulaire explique qu'elle est déjà inscrite" do
    @cat.update!(price_cents: 0, deposit_cents: 0)

    visit public_registration_path(@token)
    fill_and_submit
    assert_selector "[data-testid=inscription-confirmation]"

    visit public_registration_path(@token)
    fill_and_submit

    assert_selector "[data-testid=flash]", text: I18n.t("public.inscription.already_registered")
    assert_selector "[data-testid=registration-form]"
    assert_equal 1, Participant.count
    screenshot_fullpage("inscription-704-deja-inscrite")
  end
end
