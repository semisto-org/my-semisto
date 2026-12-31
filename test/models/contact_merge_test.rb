require "test_helper"

# Issue #29 — Fusion de contacts en double (Merge people, Basecamp art. 1182).
# Couvre Contact#merge_into!(other) : report de TOUTES les FK contact_id du perdant
# vers le gagnant, sans doublon, dans une transaction, puis suppression du perdant
# et trace via Event. Scoping hub strict + même kind.
class ContactMergeTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @actor = users(:one) # admin du hub
    Current.user = @actor
    Current.hub = @hub
    @winner = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com")
    @loser  = @hub.contacts.create!(kind: "person", first_name: "Lea", email: "lea.dup@example.com")
  end

  teardown do
    Current.user = nil
    Current.hub = nil
  end

  # Durcissement (UrlWeb) : un LinkedIn ancien du perdant qui n'est pas une
  # adresse web ne fait plus échouer la fusion ; il part aux notes du gagnant.
  test "merge keeps a free-text LinkedIn of the loser in the notes instead of failing" do
    Contact.where(id: @loser.id).update_all([ "linkedin_url = ?", "voir son profil, Léa M." ]) # brut, comme une ligne ancienne (le hash passerait par la normalisation)
    @loser.reload
    @winner.merge_into!(@loser, actor: @actor)

    assert_not Contact.exists?(@loser.id)
    assert_nil @winner.reload.linkedin_url
    assert_includes @winner.notes.to_plain_text, "LinkedIn (fiche fusionnée) : voir son profil, Léa M."
  end

  test "merge takes over a web LinkedIn of the loser, normalised" do
    Contact.where(id: @loser.id).update_all([ "linkedin_url = ?", "www.linkedin.com/in/lea" ])
    @loser.reload
    @winner.merge_into!(@loser, actor: @actor)
    assert_equal "https://www.linkedin.com/in/lea", @winner.reload.linkedin_url
  end

  test "merge reassigns the loser's participants to the winner and removes the loser" do
    p1 = Participant.create!(contact: @loser)
    p2 = Participant.create!(contact: @loser)

    assert_difference -> { Contact.count }, -1 do
      @winner.merge_into!(@loser, actor: @actor)
    end

    assert_nil Contact.find_by(id: @loser.id), "le perdant est supprimé"
    assert_equal @winner.id, p1.reload.contact_id
    assert_equal @winner.id, p2.reload.contact_id
    assert_equal 0, Participant.where(contact_id: @loser.id).count, "aucune FK orpheline"
  end

  test "merge moves the loser's tags to the winner without creating duplicates" do
    shared_tag = @hub.tags.create!(name: "bénévole")
    loser_only  = @hub.tags.create!(name: "formateur")
    @winner.tags << shared_tag
    @loser.tags << shared_tag # doublon potentiel
    @loser.tags << loser_only

    @winner.merge_into!(@loser, actor: @actor)

    @winner.reload
    assert_equal %w[bénévole formateur].sort, @winner.tags.map(&:name).sort
    # idempotence : pas de doublon de jointure
    assert_equal 1, ContactTag.where(contact_id: @winner.id, tag_id: shared_tag.id).count
    assert_equal 0, ContactTag.where(contact_id: @loser.id).count, "aucune FK orpheline"
  end

  test "merge moves the loser's organisation links to the winner without duplicates" do
    org_shared = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")
    org_loser  = @hub.contacts.create!(kind: "organisation", organisation_name: "Les 4 Sources")
    @winner.linked_organisations << org_shared
    @loser.linked_organisations << org_shared # doublon potentiel
    @loser.linked_organisations << org_loser

    @winner.merge_into!(@loser, actor: @actor)

    @winner.reload
    names = @winner.linked_organisations.map(&:display_name).sort
    assert_equal [ "Les 4 Sources", "Natagora" ], names
    assert_equal 1, ContactLink.where(person_contact_id: @winner.id, organisation_contact_id: org_shared.id).count
    assert_equal 0, ContactLink.where(person_contact_id: @loser.id).count, "aucune FK orpheline (côté personne)"
    assert_equal 0, ContactLink.where(organisation_contact_id: @loser.id).count, "aucune FK orpheline (côté organisation)"
  end

  test "merging two organisations moves links where the loser is the organisation side" do
    win_org  = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")
    lose_org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora (doublon)")
    person   = @hub.contacts.create!(kind: "person", first_name: "Inès")
    person.linked_organisations << lose_org

    win_org.merge_into!(lose_org, actor: @actor)

    assert_nil Contact.find_by(id: lose_org.id)
    assert_includes person.reload.linked_organisations.map(&:id), win_org.id
    assert_equal 0, ContactLink.where(organisation_contact_id: lose_org.id).count
  end

  test "merge logs an Event recording the merge (loser -> winner)" do
    assert_difference -> { Event.where(action: "merged").count }, 1 do
      @winner.merge_into!(@loser, actor: @actor)
    end
    event = Event.where(action: "merged").order(:created_at).last
    assert_equal @actor, event.actor
    assert_equal @loser.id, event.details["merged_contact_id"]
    assert_equal @loser.display_name, event.details["merged_display_name"]
  end

  test "merge is transactional: a failure rolls everything back" do
    Participant.create!(contact: @loser)
    # On force un échec après le report en simulant une erreur sur la suppression.
    @loser.define_singleton_method(:destroy!) { raise ActiveRecord::RecordNotDestroyed }

    assert_raises(ActiveRecord::RecordNotDestroyed) do
      @winner.merge_into!(@loser, actor: @actor)
    end

    assert Contact.exists?(@loser.id), "le perdant existe encore (rollback)"
    assert_equal 1, Participant.where(contact_id: @loser.id).count, "les FK sont revenues sur le perdant"
  end

  test "merge refuses contacts from another hub (hub isolation)" do
    other_hub = hubs(:catalunya)
    foreign = other_hub.contacts.create!(kind: "person", first_name: "Pau")

    assert_raises(Contact::MergeError) do
      @winner.merge_into!(foreign, actor: @actor)
    end
    assert Contact.exists?(foreign.id), "le contact étranger n'est pas touché"
  end

  test "merge refuses contacts of a different kind" do
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")

    assert_raises(Contact::MergeError) do
      @winner.merge_into!(org, actor: @actor)
    end
    assert Contact.exists?(org.id)
  end

  test "merge refuses to merge a contact into itself" do
    assert_raises(Contact::MergeError) do
      @winner.merge_into!(@winner, actor: @actor)
    end
  end

  # 2026-10-22 — les doublons nés de Stripe (#1616) et de Billit (#1621) portent
  # des pièces : leur fusion échouait sur les clés étrangères.
  test "merge moves revenues, supplier expenses and design holdings to the winner" do
    base = { amount_excl_vat_cents: 6000, vat_rate: "exempt", status: "received",
             date: Date.new(2026, 7, 27), received_at: Date.new(2026, 7, 27) }
    revenue = @hub.revenues.create!(base.merge(name: "Inscription — Focus", contact: @loser))
    expense = @hub.expenses.create!(name: "Facture", vat_rate: "21", amount_excl_vat_cents: 1000,
                                    invoice_date: Date.current, supplier_contact_id: @loser.id)
    design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @actor, access: "all_access")
    two_time = Project.create!(hub: @hub, name: "Le Verger", kind: "design", creator: @actor, access: "all_access")
    ProjectHolder.create!(project: design, contact: @loser, primary: true)
    ProjectHolder.create!(project: two_time, contact: @loser, primary: true)
    ProjectHolder.create!(project: two_time, contact: @winner)

    @winner.merge_into!(@loser, actor: @actor)

    assert_equal @winner.id, revenue.reload.contact_id
    assert_equal @winner.id, expense.reload.supplier_contact_id
    assert_equal [ @winner.id ], design.project_holders.pluck(:contact_id)
    assert_equal [ [ @winner.id, true ] ], two_time.project_holders.pluck(:contact_id, :primary)
  end

  test "merge fills the winner's blank fields and member link, never overwrites" do
    member = Member.create!(email: "lea.dup@example.com", name: "Lea")
    without_address = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", region: "Namur")
    @loser.update!(phone: "0475 12 34 56", region: "Liège", member: member, notes: "<p>Vue au Focus</p>")

    without_address.merge_into!(@loser, actor: @actor)

    without_address.reload
    assert_equal "lea.dup@example.com", without_address.email
    assert_equal "0475 12 34 56", without_address.phone
    assert_equal "Namur", without_address.region, "un champ rempli n'est jamais écrasé"
    assert_equal member.id, without_address.member_id
    assert_includes without_address.notes.to_plain_text, "Vue au Focus"
  end

  test "merge keeps the loser's different e-mail and phone in the winner's notes" do
    @winner.update!(phone: "0470 00 00 00")
    @loser.update!(phone: "0475 12 34 56")

    @winner.merge_into!(@loser, actor: @actor)

    notes = @winner.reload.notes.to_plain_text
    assert_includes notes, "Autre adresse (fiche fusionnée) : lea.dup@example.com"
    assert_includes notes, "Autre téléphone (fiche fusionnée) : 0475 12 34 56"
    assert_equal "lea@example.com", @winner.email
  end

  # 2026-10-24 — fusion de Clément Lecomte en 500 juste après un déploiement :
  # le vieux plan préparé refusé en pleine transaction. Le geste est rejoué une
  # fois, sur une base intacte, et la fusion passe.
  # C3 (v2) : rien ne se perd. Le financeur d'un subside et le fil de la fiche
  # absorbée (ses commentaires, ses abonnés) suivent la fiche gardée.
  test "merge moves the subsidies the loser funded to the winner" do
    winner = @hub.contacts.create!(kind: "organisation", organisation_name: "Région Exemple")
    loser = @hub.contacts.create!(kind: "organisation", organisation_name: "Region Exemple (doublon)")
    subsidy = @hub.subsidies.create!(structure: structures(:semisto_asbl), funder: loser, title: "Haies (essai)", status: "granted",
                                     granted_cents: 1_000_00, report_due_on: Date.new(2027, 3, 31))
    winner.merge_into!(loser, actor: @actor)
    assert_equal winner.id, subsidy.reload.funder_id
  end

  test "merge moves the loser's comments and subscribers under the winner's recording" do
    other = users(:two)
    comment = @loser.recording_for_spine.comment!(creator: other, body: "<p>Vue au marché</p>", summon: false)
    @winner.recording_for_spine.subscribe!(@actor)

    @winner.merge_into!(@loser, actor: @actor)

    assert_equal @winner.recording.id, comment.reload.parent_id
    assert_equal "Vue au marché", comment.recordable.body.to_plain_text.strip, "le texte du commentaire est intact"
    assert @winner.recording.subscriptions.exists?(user_id: other.id)
    assert_equal 1, @winner.recording.subscriptions.where(user_id: @actor.id).count
  end

  # C3 (relecture migration de données) : les rôles Academy sont des listes
  # d'ids en jsonb, sans clé étrangère. La fiche gardée les reprend.
  test "merge moves the loser out of a project's access and facilitator lists, without duplicates" do
    project = Project.create!(hub: @hub, name: "Stage taille (essai)", kind: "academy", creator: @actor)
    project.update_columns(access_contact_ids: [ @loser.id, 999_999 ], facilitator_ids: [ @winner.id, @loser.id ])
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs (essai)", kind: "academy", creator: @actor)
    elsewhere.update_columns(access_contact_ids: [ @loser.id ])

    @winner.merge_into!(@loser, actor: @actor)

    project.reload
    assert_equal [ @winner.id, 999_999 ], project.access_contact_ids
    assert_equal [ @winner.id ], project.facilitator_ids, "la fiche gardée y était déjà : pas de doublon"
    assert_equal [ @loser.id ], elsewhere.reload.access_contact_ids, "un projet d'un autre hub n'est pas touché"
  end

  test "merge moves the loser out of a session's facilitators" do
    project = Project.create!(hub: @hub, name: "Formation (essai)", kind: "academy", creator: @actor)
    class_session = Recording.compose!(bucket: project, creator: @actor, parent: nil,
                                recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10), ends_at: 3.days.from_now.change(hour: 12)),
                                title: "Séance (essai)").recordable
    class_session.update_columns(facilitator_ids: [ @loser.id ])

    @winner.merge_into!(@loser, actor: @actor)

    assert_equal [ @winner.id ], class_session.reload.facilitator_ids
  end

  test "merge moves the loser out of a training type's trainers, keeping strings and order" do
    type = @hub.training_types.create!(name: "Stage (essai)")
    type.update_columns(trainer_ids: [ @loser.id.to_s, @winner.id ])

    @winner.merge_into!(@loser, actor: @actor)

    assert_equal [ @winner.id ], type.reload.trainer_ids
  end

  test "merge notes a different member of the loser" do
    @winner.update!(member: members(:one_member))
    @loser.update!(member: members(:two_member))
    name = members(:two_member).name

    @winner.merge_into!(@loser, actor: @actor)

    assert_equal members(:one_member).id, @winner.reload.member_id
    assert_includes @winner.notes.to_plain_text, "Autre membre (fiche fusionnée) : #{name}"
  end

  test "merge moves the boosts, bookmarks and incoming references of the loser's record" do
    other = users(:two)
    theirs = @loser.recording_for_spine
    mine = @winner.recording_for_spine
    theirs.boosts.create!(booster: other, content: "👍")
    theirs.bookmarks.create!(user: other)
    theirs.bookmarks.create!(user: @actor)
    mine.bookmarks.create!(user: @actor)
    source = Recording.compose!(bucket: mine.bucket, creator: @actor, parent: nil, recordable: Message.new(body: "<p>x</p>"), title: "Renvoi (essai)")
    RecordingReference.create!(source_recording: source, target_recording: theirs)

    @winner.merge_into!(@loser, actor: @actor)

    assert_equal 1, mine.boosts.count
    assert_equal [ @actor.id, other.id ].sort, mine.bookmarks.pluck(:user_id).sort
    assert RecordingReference.exists?(source_recording_id: source.id, target_recording_id: mine.id)
  end

  test "liens_par_contact counts Academy roles, funded subsidies and comments, so the screen proposes the right record" do
    project = Project.create!(hub: @hub, name: "Stage (compte)", kind: "academy", creator: @actor)
    project.update_columns(access_contact_ids: [ @loser.id ], facilitator_ids: [ @loser.id.to_s ])
    @hub.training_types.create!(name: "Type (compte)").update_columns(trainer_ids: [ @loser.id ])
    @hub.subsidies.create!(structure: structures(:semisto_asbl), funder: @loser, title: "Haies (compte)", status: "granted",
                           granted_cents: 1_000_00, report_due_on: Date.new(2027, 3, 31))
    @loser.recording_for_spine.comment!(creator: users(:two), body: "<p>Vue</p>", summon: false)

    links = ContactDuplicates.links_by_contact([ @winner.id, @loser.id ])

    assert_equal 3, links[@loser.id][:roles]
    assert_equal 1, links[@loser.id][:subsides]
    assert_equal 1, links[@loser.id][:commentaires]
    assert_equal 0, links[@winner.id][:roles]
    assert_equal 0, links[@winner.id][:factures]
  end

  test "transaction_rejouable rejoue une fois après un plan préparé périmé" do
    attempts = 0
    Contact.transaction_rejouable do
      attempts += 1
      raise ActiveRecord::PreparedStatementCacheExpired, "cached plan must not change result type" if attempts == 1
    end
    assert_equal 2, attempts
  end

  test "transaction_rejouable ne rejoue qu'une fois" do
    attempts = 0
    assert_raises(ActiveRecord::PreparedStatementCacheExpired) do
      Contact.transaction_rejouable do
        attempts += 1
        raise ActiveRecord::PreparedStatementCacheExpired, "toujours périmé"
      end
    end
    assert_equal 2, attempts
  end
end
