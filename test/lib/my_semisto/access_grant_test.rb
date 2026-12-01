require "test_helper"

# Mandat Michael 2026-07-10 — accès My Semisto ACCORDÉS à une activité (l'organisateur,
# le formateur…) en plus des participants, parité legacy `access_contact_ids`.
# Prouve la résolution AU NIVEAU MODÈLE : AccessibleActivities (le membre voit la
# formation, cross-hub) + ActivityRights (droits d'un PARTICIPANT : lecture, PAS d'upload).
class MySemistoAccessGrantTest < ActiveSupport::TestCase
  setup do
    @member    = members(:one_member) # one@example.com → users(:one)
    @user      = users(:one)
    @wallonie  = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
  end

  def create_activity(hub: @wallonie, name: "Formation")
    Project.create!(hub: hub, name: name, kind: "academy", creator: @user, academy_status: "confirmed")
  end

  # Accorde l'accès en posant un CONTACT du membre dans access_contact_ids.
  def grant_access(activity, member: @member, by: :member_id)
    contact =
      if by == :email
        Contact.create!(hub: activity.hub, kind: "person", first_name: "Acc", last_name: "Edant", email: member.email)
      else
        Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
          c.kind = "person"; c.first_name = "Acc"; c.last_name = "Edant"; c.email = member.email
        end
      end
    activity.update!(access_contact_ids: (activity.access_contact_ids | [ contact.id ]))
    contact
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

  def make_trainer(activity, member: @member)
    contact = Contact.pour_utilisateur!(activity.hub, User.find_by!(member_id: member.id))
    activity.update!(facilitator_ids: (activity.facilitator_ids | [ contact.id ]))
  end

  # ── AccessibleActivities ────────────────────────────────────────────────────
  test "un membre listé dans access_contact_ids voit la formation" do
    act = create_activity(name: "Accès accordé")
    grant_access(act)
    assert_includes MySemisto::AccessibleActivities.for(@member).all, act
  end

  test "accès accordé résolu par EMAIL seul (contact sans member_id)" do
    act = create_activity(name: "Par email")
    grant_access(act, by: :email)
    assert_includes MySemisto::AccessibleActivities.for(@member).all, act
  end

  test "accès accordé agrégé CROSS-HUB (comme les inscriptions, ISC-280)" do
    wal = create_activity(hub: @wallonie,  name: "Wallonie accès")
    cat = create_activity(hub: @catalunya, name: "Catalunya accès")
    grant_access(wal); grant_access(cat)
    ids = MySemisto::AccessibleActivities.for(@member).all.map(&:id)
    assert_includes ids, wal.id
    assert_includes ids, cat.id
  end

  test "sans accès ni inscription → la formation n'est pas accessible (404 opaque)" do
    act = create_activity(name: "Aucune relation")
    assert_nil MySemisto::AccessibleActivities.for(@member).find(act.id)
  end

  # ── ActivityRights — droits d'un PARTICIPANT (lecture, PAS d'upload) ─────────
  test "l'accédant a les droits d'un participant : lecture oui, upload NON" do
    act = create_activity(name: "Droits accédant")
    grant_access(act)
    r = MySemisto::ActivityRights.for(@member, act)
    assert r.access_granted?, "l'accédant est reconnu"
    assert r.can_read?,       "il voit la fiche (docs visibles)"
    refute r.registered?,     "il n'est PAS inscrit (pas de Participant)"
    refute r.granted?,        "il n'est PAS formateur"
    refute r.can_upload?,     "PAS d'upload formateur"
  end

  test "accédant ET formateur → upload autorisé (règle formateur l'emporte)" do
    act = create_activity(name: "Accédant + formateur")
    grant_access(act)
    make_trainer(act)
    r = MySemisto::ActivityRights.for(@member, act)
    assert r.can_upload?, "formateur non inscrit ⇒ upload"
  end

  test "aucun accès accordé → access_granted? faux" do
    act = create_activity(name: "Sans accès")
    refute MySemisto::ActivityRights.for(@member, act).access_granted?
  end

  # 2026-10-07 — les animateurs sont des CONTACTS : un formateur sans compte
  # Terranova (aucun User) est formateur quand même, et ses dépôts sont signés
  # par le créateur de l'activité.
  test "formateur = contact animateur, même sans compte Terranova" do
    membre = Member.create!(email: "exterieur@example.org", name: "Formatrice Extérieure", locale: "fr")
    act = create_activity(name: "Animée par une extérieure")
    contact = Contact.create!(hub: act.hub, kind: "person", first_name: "Formatrice", last_name: "Extérieure",
                              email: "exterieur@example.org")
    act.update!(facilitator_ids: [ contact.id ])

    assert_includes MySemisto::AccessibleActivities.for(membre).all, act
    droits = MySemisto::ActivityRights.for(membre, act)
    assert droits.granted?
    assert droits.can_upload?
    assert_equal @user, droits.uploader_user
  end
end
