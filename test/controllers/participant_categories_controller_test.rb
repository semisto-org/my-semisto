require "test_helper"

# Academio — édition d'un tarif (`ParticipantCategory`) existant. Le tarif est la
# source de vérité de la facturation du formulaire public : il doit rester
# corrigeable (incident prod #353 — acompte à 0 divergeant du Project). Couvre
# l'édition, l'isolation multi-hub (404) et le reflet bout-en-bout côté public.
class ParticipantCategoriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one) # admin de wallonie ET de catalunya
    @wallonie = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    @activity = Project.create!(hub: @wallonie, name: "Initiation forêt-jardin", kind: "academy",
      registration_mode: "open", academy_status: "planned", creator: @admin)
    @activity.project_memberships.create!(user: @admin)
    @list_rec = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @admin).root_recording
    @list = @list_rec.recordable
    @cat_rec = Recording.compose!(bucket: @activity, creator: @admin, parent: @list_rec,
      recordable: ParticipantCategory.new(label: "Cursus complet", price_cents: 360000, deposit_cents: 0))
    @cat = @cat_rec.recordable
    @token = @list.ensure_registration_token!
  end

  test "un membre du hub corrige l'acompte d'un tarif existant" do
    sign_in_as @admin
    post switch_hub_path(@wallonie)

    patch participant_category_path(@cat), params: { participant_category: {
      label: "Cursus complet", price_euros: "3600", deposit_euros: "350", quota: "12"
    } }

    # Les tarifs se règlent dans « Réglages de la formation » (section Prix) : on y revient.
    assert_redirected_to edit_project_training_path(@list_rec.bucket, anchor: "activity-price")
    @cat.reload
    assert_equal 35000, @cat.deposit_cents
    assert_equal 360000, @cat.price_cents
    assert_equal 12, @cat.quota
  end

  test "isolation multi-hub — un admin d'un autre hub ne peut pas éditer le tarif (404)" do
    sign_in_as @admin
    post switch_hub_path(@catalunya) # @admin bascule sur un hub qui ne possède PAS le tarif

    patch participant_category_path(@cat), params: { participant_category: { deposit_euros: "999" } }

    assert_response :not_found
    assert_equal 0, @cat.reload.deposit_cents, "l'acompte ne doit pas changer depuis un autre hub"
  end

  test "l'acompte corrigé est celui servi par le formulaire d'inscription public" do
    sign_in_as @admin
    post switch_hub_path(@wallonie)
    patch participant_category_path(@cat), params: { participant_category: { deposit_euros: "350" } }

    get public_inscription_path(@token)
    assert_response :success
    assert_select "[data-testid=category-radio][data-deposit-cents=?]", "35000"
  end

  # 2026-11-04 — supprimer un « autre tarif ».
  def add_other_tariff(label = "Enfant")
    Recording.compose!(bucket: @activity, creator: @admin, parent: @list_rec,
      recordable: ParticipantCategory.new(label: label, price_cents: 18000))
  end

  test "un autre tarif sans inscription part à la corbeille" do
    other = add_other_tariff
    sign_in_as @admin
    post switch_hub_path(@wallonie)

    delete participant_category_path(other.recordable)

    assert_redirected_to edit_project_training_path(@activity, anchor: "activity-price")
    assert_equal "trashed", other.reload.status
    assert_equal [ @cat ], @list.reload.categories
  end

  test "un tarif utilisé par une inscription ne se supprime pas" do
    other = add_other_tariff
    contact = Contact.create!(hub: @wallonie, first_name: "Lou", last_name: "Test", email: "lou@example.org")
    Recording.compose!(bucket: @activity, creator: @admin, parent: @list_rec,
      recordable: Participant.new(contact: contact, participant_category: other.recordable))
    sign_in_as @admin
    post switch_hub_path(@wallonie)

    delete participant_category_path(other.recordable)

    assert_equal "active", other.reload.status
    assert_match "1 inscription", flash[:alert]
  end

  test "le prix de base ne se supprime pas" do
    add_other_tariff
    sign_in_as @admin
    post switch_hub_path(@wallonie)

    delete participant_category_path(@cat)

    assert_equal "active", @cat_rec.reload.status
  end

  test "isolation multi-hub — supprimer depuis un autre hub rend 404" do
    other = add_other_tariff
    sign_in_as @admin
    post switch_hub_path(@catalunya)

    delete participant_category_path(other.recordable)

    assert_response :not_found
    assert_equal "active", other.reload.status
  end

  test "Réglages : chaque champ d'un autre tarif a son libellé, et un bouton Supprimer" do
    other = add_other_tariff
    sign_in_as @admin
    post switch_hub_path(@wallonie)

    get edit_project_training_path(@activity)

    assert_response :success
    assert_select "[data-testid=category-#{other.recordable.id}]" do
      assert_select "label", text: "Prix (€)"
      assert_select "label", text: "Acompte (€)"
      assert_select "label", text: "Places max."
      assert_select "[data-testid=delete-category]"
    end
  end
end
