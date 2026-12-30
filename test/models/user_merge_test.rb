require "test_helper"

# #549 — fusion de deux comptes en double. Le scénario construit du contenu
# représentatif de CHAQUE mécanique (réécriture simple, dédup sous index unique,
# memberships avec montée de rôle, brouillons jsonb, silences croisés, collapse
# d'adhésion avec cotisations qui voyagent, alias d'email), fusionne, puis
# vérifie qu'AUCUNE référence ne pointe plus vers l'absorbé — en itérant les
# registres eux-mêmes, pas une liste recopiée.
class UserMergeTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)

    @survivor = User.create!(email_address: "gagnant@example.com", password: "password", full_name: "Michael G.")
    @absorbed = User.create!(email_address: "perdant@example.com", password: "password", full_name: "Michael P.")

    # Wallonie : les deux comptes (survivant simple membre, absorbé ADMIN → la
    # fusion doit monter le survivant). Catalunya : l'absorbé seul (transmise).
    Membership.create!(user: @survivor, hub: @hub, role: "member")
    Membership.create!(user: @absorbed, hub: @hub, role: "admin")
    Membership.create!(user: @absorbed, hub: @autre_hub, role: "member")
  end

  def build_content!
    @project = Project.create!(hub: @hub, name: "Projet fusion", kind: "circle", creator: @admin)
    @project.project_memberships.create!(user: @survivor)
    @project.project_memberships.create!(user: @absorbed)
    board = @project.install_tool!(kind: "message_board", creator: @admin).root_recording

    @message = Recording.compose!(bucket: @project, creator: @absorbed, parent: board,
                                  recordable: Message.new, title: "Écrit par l'absorbé")
    @comment = Recording.compose!(bucket: @project, creator: @absorbed, parent: @message,
                                  recordable: Comment.new, title: nil)
    Boost.create!(boostable: @message, booster: @absorbed, content: "🔥")

    # Abonnements : l'absorbé suit le message ; les DEUX suivent le commentaire
    # (chemin dédup : la ligne du survivant gagne).
    Subscription.create!(user: @absorbed, subscribable: @message)
    Subscription.create!(user: @absorbed, subscribable: @comment)
    Subscription.create!(user: @survivor, subscribable: @comment)

    todoset = @project.install_tool!(kind: "todoset", creator: @admin).root_recording
    @todolist = Recording.compose!(bucket: @project, creator: @admin, parent: todoset,
                                   recordable: Todolist.new, title: "Liste")
    @todo = Recording.compose!(bucket: @project, creator: @admin, parent: @todolist,
                               recordable: Todo.new, title: "Tâche partagée")
    TodoAssignment.create!(todo: @todo.recordable, user: @absorbed, assigner: @admin)
    TodoAssignment.create!(todo: @todo.recordable, user: @survivor, assigner: @admin)

    Timesheet.create!(user: @absorbed, worked_on: Date.current, hours: 3.5)
    Timesheet.create!(user: @survivor, worked_on: Date.current, hours: 1.0)

    # Brouillons : celui de l'absorbé change de main ; celui de l'admin qui
    # voulait « prévenir » l'absorbé doit désormais prévenir le survivant.
    Draft.create!(user: @absorbed, hub: @hub, kind: "message", body: "brouillon",
                  notify_mode: "selected", notify_user_ids: [ @survivor.id ])
    @draft_admin = Draft.create!(user: @admin, hub: @hub, kind: "message", body: "note",
                                 notify_mode: "selected", notify_user_ids: [ @absorbed.id ])

    # Silences croisés (paire réflexive à purger) + doublon vers l'admin.
    Mute.create!(muter: @absorbed, muted: @survivor)
    Mute.create!(muter: @survivor, muted: @absorbed)
    Mute.create!(muter: @absorbed, muted: @admin)
    Mute.create!(muter: @survivor, muted: @admin)

    # Adhésions (auto-créées par les memberships) : cotisation payée DES DEUX
    # côtés en Wallonie → collapse + signal « payé deux fois ».
    [ @survivor, @absorbed ].each do |user|
      enrollment = MemberEnrollment.find_by!(member_id: user.member_id, hub: @hub)
      enrollment.membership_fees.create!(hub: @hub, source: "offered_manual", status: "paid",
                                         paid_at: Time.current, starts_on: Date.current,
                                         ends_on: Date.current + 1.year, amount_cents: 3000)
    end

    # Meurent avec l'absorbé : session et jeton API.
    @absorbed.sessions.create!
    ApiToken.create!(user: @absorbed, hub: @hub, name: "jeton perdu", scopes: %w[projecto])
  end

  test "la fusion déplace tout, monte le rôle, colle l'alias et ne laisse AUCUNE référence" do
    build_content!
    absorbed_id = @absorbed.id
    absorbed_member_id = @absorbed.member_id
    absorbed_email = @absorbed.email_address

    preview = @survivor.merge_preview(@absorbed)
    assert_equal 2, preview[:recordings]
    assert_equal 1, preview[:comments]
    assert_equal 1, preview[:boosts]
    assert_equal 1, preview[:assignments]
    assert_in_delta 3.5, preview[:timesheet_hours]
    assert_equal 2, preview[:enrollments]
    assert_includes preview[:double_paid_hubs], @hub.name

    @survivor.merge_into!(@absorbed, actor: @admin)

    # Le compte absorbé a disparu, son email est un alias du survivant.
    assert_not User.exists?(absorbed_id)
    alias_row = @survivor.email_aliases.find_by!(email_address: absorbed_email)
    assert alias_row
    # La résolution par email (chemin Action Mailbox) retombe sur le survivant.
    assert_equal @survivor,
      @hub.users.joins(:email_aliases).find_by(user_email_aliases: { email_address: absorbed_email })

    # Rôles : monté en Wallonie (l'absorbé y était admin), transmis en Catalunya.
    assert_equal "admin", Membership.find_by!(user: @survivor, hub: @hub).role
    assert_equal "member", Membership.find_by!(user: @survivor, hub: @autre_hub).role

    # Contenu : recordings, boost, assignation dédupliquée, heures additionnées.
    assert_equal @survivor.id, @message.reload.creator_id
    assert_equal 1, TodoAssignment.where(todo_id: @todo.recordable_id, user_id: @survivor.id).count
    assert_in_delta 4.5, Timesheet.where(user_id: @survivor.id).sum(:hours).to_f

    # Brouillon de l'admin : « prévenir » vise désormais le survivant.
    assert_equal [ @survivor.id ], @draft_admin.reload.notify_user_ids

    # Silences : plus de paire réflexive, un seul silence vers l'admin.
    assert_equal 0, Mute.where(muter_id: @survivor.id, muted_id: @survivor.id).count
    assert_equal 1, Mute.where(muter_id: @survivor.id, muted_id: @admin.id).count

    # Adhésions : UNE par hub, les cotisations des deux côtés rangées dessus.
    walonne = MemberEnrollment.where(member_id: @survivor.member_id, hub: @hub)
    assert_equal 1, walonne.count
    assert_equal 2, walonne.first.membership_fees.where(status: "paid").count
    assert MemberEnrollment.exists?(member_id: @survivor.member_id, hub: @autre_hub)

    # L'Event consigne qui, quand, quels comptes — et le signal « payé deux fois ».
    event = Event.find_by!(action: "user_merged", target: @survivor)
    assert_equal @admin.id, event.actor_id
    assert_equal absorbed_email, event.details.dig("merged_user", "email")
    assert_includes event.details["double_paid_hubs"], @hub.name

    # LE critère : plus une seule référence vers l'absorbé, registre en main.
    conn = ActiveRecord::Base.connection
    (UserMerge::MOVES.keys + UserMerge::DISCARDS + UserMerge::SPECIALS).each do |fk|
      table, column = fk.split(".")
      remaining = conn.select_value("SELECT COUNT(*) FROM #{table} WHERE #{column} = #{absorbed_id}")
      assert_equal 0, remaining.to_i, "#{fk} pointe encore vers le compte absorbé"
    end
    assert_not Member.exists?(absorbed_member_id)
    (UserMerge::MEMBER_MOVES.keys + UserMerge::MEMBER_SPECIALS).each do |fk|
      table, column = fk.split(".")
      remaining = conn.select_value("SELECT COUNT(*) FROM #{table} WHERE #{column} = #{absorbed_member_id}")
      assert_equal 0, remaining.to_i, "#{fk} pointe encore vers le membre absorbé"
    end
  end

  test "les gardes : soi-même, compte IA, acteur absorbé, fusion en chaîne des alias" do
    assert_raises(User::MergeError) { @survivor.merge_into!(@survivor, actor: @admin) }
    assert_raises(User::MergeError) { @survivor.merge_into!(User.nova, actor: @admin) }
    assert_raises(User::MergeError) { @survivor.merge_into!(@absorbed, actor: @absorbed) }

    # Alias hérité d'une fusion antérieure : il suit le survivant.
    former = UserEmailAlias.create!(user: @absorbed, email_address: "tres-vieux@example.com")
    @survivor.merge_into!(@absorbed, actor: @admin)
    assert_equal @survivor.id, former.reload.user_id
  end

  test "un alias ne peut pas faire d'ombre à un compte vivant" do
    duplicate = UserEmailAlias.new(user: @survivor, email_address: @absorbed.email_address)
    assert_not duplicate.valid?
  end
end
