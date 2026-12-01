require "test_helper"

# Retour Michael 2026-07-11 — l'annuaire affichait comme « suivies » des activités
# que le membre COORDONNAIT (accès accordé) sans y être inscrit. Prouve la
# séparation AU NIVEAU MODÈLE : `participations` = inscriptions SEULES
# (participant_project_ids), tandis que `relation`/`all`/`find` restent l'UNION
# complète (participations + formateur + access_contact_ids, ISC-267) pour
# l'accès portail Academy.
class MySemistoAccessibleActivitiesTest < ActiveSupport::TestCase
  setup do
    @member   = members(:one_member) # one@example.com → users(:one)
    @user     = users(:one)
    @wallonie = hubs(:wallonie)
  end

  def create_activity(name)
    Project.create!(hub: @wallonie, name: name, kind: "academy", creator: @user, academy_status: "confirmed")
  end

  def enroll(activity, member: @member)
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"; c.first_name = "Part"; c.last_name = "Icipant"; c.email = member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
  end

  # Accorde l'accès My Semisto (coordination) via access_contact_ids, SANS inscription.
  def grant_access(activity, member: @member)
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"; c.first_name = "Coord"; c.last_name = "Inateur"; c.email = member.email
    end
    activity.update!(access_contact_ids: (activity.access_contact_ids | [ contact.id ]))
  end

  def make_trainer(activity, member: @member)
    contact = Contact.pour_utilisateur!(activity.hub, User.find_by!(member_id: member.id))
    activity.update!(facilitator_ids: (activity.facilitator_ids | [ contact.id ]))
  end

  # ── participations : inscriptions SEULES ────────────────────────────────────
  test "un participant inscrit apparaît dans participations" do
    act = create_activity("Inscription réelle")
    enroll(act)
    assert_includes MySemisto::AccessibleActivities.for(@member).participations, act
  end

  test "un coordinateur non inscrit (access_contact_ids) N'apparaît PAS dans participations" do
    act = create_activity("Coordonnée, pas suivie")
    grant_access(act)
    resolver = MySemisto::AccessibleActivities.for(@member)
    refute_includes resolver.participations, act
    # … mais l'UNION d'accès (portail Academy) reste intacte.
    assert_includes resolver.all, act
  end

  test "un formateur non inscrit (facilitator_ids) N'apparaît PAS dans participations" do
    act = create_activity("Animée, pas suivie")
    make_trainer(act)
    resolver = MySemisto::AccessibleActivities.for(@member)
    refute_includes resolver.participations, act
    assert_includes resolver.all, act
  end

  test "participations est ordonnée par nom et exclut la corbeille" do
    b = create_activity("Boutures"); enroll(b)
    a = create_activity("Ateliers greffe"); enroll(a)
    t = create_activity("Trashée"); enroll(t); t.update!(status: "trashed")
    assert_equal [ a, b ], MySemisto::AccessibleActivities.for(@member).participations
  end
end
