require "test_helper"

# 2026-10-28 (Michael) — « un breadcrumb cohérent pour toutes les pages de la
# section Academy ». Une seule règle (`AcademioHelper#academio_crumbs`) :
#
#   Academy › onglet › parents de la page
#
# Ce test parcourt TOUTES les pages GET d'Academio et lit la barre de chacune.
# Avant, les pages d'onglet ne disaient que « Academy » et huit fiches n'avaient
# aucune barre, chacune avec son lien de retour maison.
class AcademioBreadcrumbWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @type = @hub.training_types.create!(name: "Taille douce", color: TrainingType::COLORS.first, experience: true)
    @lieu = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    @idee = @hub.idea_notes.create!(title: "Atelier greffe")
    @code = @hub.promo_codes.create!(code: "AUTOMNE10", discount_kind: "percent", percent_off: 10)
    @date = @hub.experience_slots.create!(date: 30.days.from_now.to_date, training_type: @type, start_time: "09:30",
                                          end_time: "16:30", status: ExperienceSlot::STATUSES.first,
                                          proposals_deadline: 20.days.from_now.to_date)
    @contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin")
    @contact.ranger_dans_academy!
  end

  # [chemin, fil attendu]. Le dernier maillon n'est jamais la page elle-même,
  # sauf la rubrique : le titre d'une page d'onglet est « Academy ».
  def pages
    [
      [ academio_activities_path, %w[Academy Activités] ],
      [ academio_activity_path(@type), [ "Academy", "Activités", "Types d'activité" ] ],
      [ academio_tasks_path, %w[Academy Tâches] ],
      [ academio_ideas_path, %w[Academy Idées] ],
      [ edit_academio_idea_path(@idee), %w[Academy Idées] ],
      [ academio_participants_path, %w[Academy Annuaire] ],
      [ academio_facilitators_path, %w[Academy Annuaire] ],
      [ academio_venues_path, %w[Academy Annuaire] ],
      [ academio_contacts_path, %w[Academy Annuaire] ],
      [ academio_contact_path(@contact), %w[Academy Annuaire] ],
      [ edit_academio_contact_path(@contact), [ "Academy", "Annuaire", @contact.display_name ] ],
      [ new_academio_contact_path, [ "Academy", "Annuaire", "Réseau Academy" ] ],
      [ academio_finances_path, %w[Academy Reporting] ],
      [ academio_reporting_path, %w[Academy Reporting] ],
      [ academio_experience_slots_path, %w[Academy Activités] ],
      [ edit_academio_experience_slot_path(@date), %w[Academy Activités] ],
      [ academio_experience_trainers_path, %w[Academy Activités] ],
      [ academio_experience_agreement_path, %w[Academy Activités] ],
      [ academio_experience_share_rules_path, %w[Academy Activités] ],
      [ academio_experience_conversations_path, %w[Academy Activités] ],
      [ academio_documents_path, %w[Academy Documents] ],
      [ academio_locations_path, %w[Academy Réglages] ],
      [ edit_academio_location_path(@lieu), %w[Academy Réglages Lieux] ],
      [ academio_types_path, %w[Academy Activités] ],
      [ new_academio_type_path, [ "Academy", "Activités", "Types d'activité" ] ],
      [ edit_academio_type_path(@type), [ "Academy", "Activités", "Types d'activité" ] ],
      [ edit_academio_type_path(@type, retour: "activite"), [ "Academy", "Activités", "Taille douce" ] ],
      [ academio_promo_codes_path, %w[Academy Réglages] ],
      [ edit_academio_promo_code_path(@code), [ "Academy", "Réglages", "Codes promo" ] ]
    ]
  end

  test "chaque page d'Academy porte le fil Academy › onglet › parents" do
    pages.each do |path, attendu|
      get path
      assert_response :success, path
      fil = css_select("[data-testid=perma-crumbs]").map { |n| n.text.squish }
      assert_equal 1, fil.size, "#{path} : une et une seule barre"
      assert_equal attendu.join(" › "), fil.first, path
      assert_select "[data-testid=perma-crumbs] a[href=?]", academio_root_path, { text: "Academy" }, path
    end
  end

  test "les liens de retour maison ont disparu au profit du fil" do
    get academio_activity_path(@type)
    assert_select "[data-testid=back-to-catalogue]", count: 0
    assert_select "[data-testid=perma-crumbs] a[href=?]", academio_types_path, text: "Types d'activité"

    get edit_academio_location_path(@lieu)
    assert_select "[data-testid=perma-crumbs] a[href=?]", academio_locations_path, text: "Lieux"
    # 2026-10-28 — « Réglages » est un onglet : il mène à son premier sous-onglet.
    assert_select "[data-testid=perma-crumbs] a[href=?]", academio_locations_path, text: "Réglages"
  end
end
