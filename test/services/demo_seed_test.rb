require "test_helper"

# #893 — les projets de démonstration.
#
# Le test qui porte l'issue n'est PAS celui de la génération : c'est celui du
# RETRAIT. Une démo se joue en production, sur le hub réel de Semisto ; ce qui
# décide si on peut la lancer, c'est de savoir qu'on peut la défaire sans laisser
# de résidu. D'où l'ordre des cas ci-dessous : on mesure, on génère, on retire,
# on revérifie que rien n'a bougé.
#
# Le second pilier porte sur des VALEURS MÉTIER — heures, recette attendue,
# inscrits — et pas sur un compte de lignes : un compte de lignes identique ne
# dirait pas que le total d'heures du hub est revenu au même chiffre.
class DemoSeedTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "admin" }
    @hub.poles.find_or_create_by!(canonical_key: "academy") { |p| p.label = "Academy" }
    @hub.poles.find_or_create_by!(canonical_key: "design_lab") { |p| p.label = "Design Lab" }
    # Un hub RÉEL a déjà son QG et son compte Nova. On les monte ici pour que la
    # photo de référence soit celle d'une production, et non celle d'un hub vide.
    # Ce n'est pas du décor : un contact est un recordable qui vit DANS le QG
    # (`Contact#ensure_recording`), donc la démo y écrit — et le retrait doit
    # nettoyer jusque-là. Sans QG préexistant, le round-trip en créerait un et
    # l'écart serait imputé à la démo alors qu'il vient du hub.
    @hq = @hub.ensure_hq!(@user)
    User.nova
    Current.hub = @hub
    Current.user = nil
  end

  teardown { Current.reset }

  def sow_seeds = Demo::Seeder.new(hub: @hub, user: @user).call
  def remove(**opts) = Demo::Teardown.new(hub: @hub).call(**opts)

  # ── Le contenu ─────────────────────────────────────────────────────────────

  test "deux projets naissent, l'un formation côté Academy, l'autre design côté Design Lab" do
    projects = sow_seeds.projects

    training = projects.find { |p| p.kind == "academy" }
    design = projects.find { |p| p.kind == "design" }

    assert training, "pas de projet de formation"
    assert design, "pas de projet de design"
    assert_equal "academy", training.pole.canonical_key
    assert_equal "design_lab", design.pole.canonical_key
    assert training.demo?, "le projet de formation ne porte pas le marqueur"
    assert design.demo?, "le projet de design ne porte pas le marqueur"
  end

  test "chaque projet traverse au moins six outils, et aucun n'est vide" do
    sow_seeds.projects.each do |project|
      tools = project.tools.reload
      assert_operator tools.size, :>=, 6,
        "#{project.name} : #{tools.size} outils seulement (#{tools.map(&:kind).join(', ')})"

      tools.each do |tool|
        root = tool.root_recording
        content =
          if tool.kind == "campfire"
            root.recordable.lines.count
          else
            root.children.count
          end
        assert_operator content, :>, 0,
          "#{project.name} / #{tool.kind} : écran vide en pleine démonstration"
      end
    end
  end

  test "les dates sont relatives au jour de la génération, avec du passé et de l'à-venir" do
    sow_seeds.projects.each do |project|
      dates = project.recordings.where(recordable_type: "ScheduleEntry").preload(:recordable)
                    .filter_map { |r| r.recordable&.starts_at&.to_date }
      assert dates.any? { |d| d < Date.current }, "#{project.name} : aucune session passée"
      assert dates.any? { |d| d > Date.current }, "#{project.name} : aucune session à venir"

      due_dates = project.recordings.where(recordable_type: "Todo").preload(:recordable)
                        .filter_map { |r| r.recordable&.due_on }
      assert due_dates.any? { |d| d < Date.current }, "#{project.name} : aucune échéance passée"
      assert due_dates.any? { |d| d > Date.current }, "#{project.name} : aucune échéance à venir"
    end
  end

  # Le filet contre la régression la plus probable de cette issue : quelqu'un
  # « corrige » une date en la figeant. Le test avance l'horloge de six mois et
  # regénère — si une date était en dur, elle serait au passé.
  test "regénérée six mois plus tard, la démo est encore crédible" do
    sow_seeds
    remove

    travel 6.months do
      project = sow_seeds.projects.first
      future = project.recordings.where(recordable_type: "ScheduleEntry").preload(:recordable)
                      .filter_map { |r| r.recordable&.starts_at }
      assert future.any? { |t| t > Time.current },
        "toutes les sessions sont au passé : une date a été figée"
    end
  end

  test "le porteur de la démo est membre de ses deux projets, et personne d'autre" do
    sow_seeds.projects.each do |project|
      humans = project.members.reject(&:ai?)
      assert_equal [ @user ], humans,
        "#{project.name} : membres humains #{humans.map(&:email_address).inspect}"
    end
  end

  test "le projet de formation porte des inscrits, adossés à des contacts de démonstration" do
    training = sow_seeds.projects.find { |p| p.kind == "academy" }
    registrants = training.recordings.where(recordable_type: "Participant").preload(:recordable)

    assert_operator registrants.count, :>=, 8
    contacts = registrants.map { |r| r.recordable.contact }
    assert contacts.all?(&:demo?), "un participant s'appuie sur un contact RÉEL"
    assert contacts.all? { |c| c.email.end_with?("@demo.invalid") },
      "une adresse de démonstration est délivrable : #{contacts.map(&:email).join(', ')}"
  end

  # ── Le retrait — le cœur de l'issue ────────────────────────────────────────

  test "générer puis retirer ramène la base exactement à son point de départ" do
    before = base_photo

    sow_seeds
    assert_not_equal before, base_photo, "la génération n'a rien créé — le test ne prouverait rien"

    remove

    assert_equal before, base_photo
  end

  test "le retrait ne laisse rien à la corbeille, ni recording ni projet" do
    projects = sow_seeds.projects
    ids = projects.map(&:id)

    # On jette dans la corbeille AVANT de retirer : c'est le piège évident, et
    # c'est l'état dans lequel une démo finit vraiment (on range en jetant).
    projects.first.recordings.where(recordable_type: "Message").first.update!(status: "trashed")
    projects.last.update!(status: "trashed")

    remove

    assert_empty Recording.where(bucket_id: ids), "des enregistrements survivent à la corbeille"
    assert_empty Project.where(id: ids), "un projet mis à la corbeille a échappé au retrait"
    assert_empty @hub.contacts.demos, "des contacts de démonstration restent dans le CRM"
  end

  # Le résidu le moins visible de toute l'issue : un contact est un RECORDABLE, et
  # il vit dans le QG du hub, pas dans le projet de démonstration. Les fiches des
  # inscrits atterrissent donc dans un projet qu'on ne détruit pas — c'est
  # exactement le genre de trace qui survit à un retrait « réussi ».
  test "le retrait ne laisse aucune fiche de contact dans le QG du hub" do
    before = @hq.recordings.count
    sow_seeds
    assert_operator @hq.recordings.count, :>, before,
      "les contacts n'ont rien écrit dans le QG : le test ne prouverait rien"

    remove

    assert_equal before, @hq.recordings.reload.count
  end

  test "le retrait n'emporte ni les pôles, ni les comptes, ni leurs droits" do
    poles = @hub.poles.order(:id).pluck(:id, :canonical_key)
    rights = Membership.where(hub: @hub).order(:id).pluck(:user_id, :role)
    accounts = User.order(:id).pluck(:id, :email_address, :first_name, :last_name)

    sow_seeds
    remove

    assert_equal poles, @hub.poles.reload.order(:id).pluck(:id, :canonical_key)
    assert_equal rights, Membership.where(hub: @hub).order(:id).pluck(:user_id, :role)
    assert_equal accounts, User.order(:id).pluck(:id, :email_address, :first_name, :last_name)
  end

  test "le retrait refuse de détruire un projet de démonstration qui porte de la comptabilité" do
    project = sow_seeds.projects.first
    @hub.revenues.create!(project: project, date: Date.current, amount_excl_vat_cents: 12_000,
                          total_incl_vat_cents: 12_000, name: "Recette collée par erreur",
                          structure: structures(:semisto_asbl))

    error = assert_raises(Demo::Teardown::Blocked) { remove }
    assert_match(/comptabilité/, error.message)
    assert Project.exists?(project.id), "le projet a été détruit malgré le refus"
  end

  test "le compte à blanc dit ce qui partirait, sans rien détruire" do
    sow_seeds
    result = remove(dry_run: true)

    assert_equal 2, result.projects.size
    assert_operator result.recordings, :>, 0
    assert_operator result.contacts, :>, 0
    assert_equal 2, @hub.projects.demos.count, "le compte à blanc a détruit quelque chose"
  end

  # ── L'idempotence ──────────────────────────────────────────────────────────

  test "rejouée, la génération ne crée pas de doublon" do
    sow_seeds
    after_one = base_photo

    result = sow_seeds

    assert_equal after_one, base_photo
    assert_equal 0, result.created
    assert_equal 2, result.existing
  end

  # ── Les agrégats métier ────────────────────────────────────────────────────

  test "les heures du hub sont identiques avant génération et après retrait" do
    before = hub_hours
    sow_seeds
    remove

    assert_equal before, hub_hours
  end

  test "les heures de démonstration n'entrent JAMAIS dans le total du hub, même pendant la démo" do
    before = hub_hours
    projects = sow_seeds.projects

    set = projects.sum { |p| p.recordings.where(recordable_type: "Timesheet").count }
    assert_operator set, :>, 0, "aucune heure pointée : le test ne prouverait rien"

    assert_equal before, hub_hours,
      "des heures de démonstration sont entrées dans le rapport du hub"
  end

  test "le chiffre d'affaires du hub ne bouge pas — la démo ne crée aucune recette" do
    before = hub_turnover
    projects = sow_seeds.projects

    assert_equal before, hub_turnover
    projects.each do |p|
      assert_equal 0, p.revenues.count, "#{p.name} porte une recette"
      assert_equal 0, p.expenses.count, "#{p.name} porte une dépense"
    end
  end

  test "la recette attendue du hub ignore les inscrits de démonstration" do
    training = sow_seeds.projects.find { |p| p.kind == "academy" }

    expected = Academio::ExpectedRevenue.new(@hub, [ training.id ]).total_cents
    assert_operator expected, :>, 0, "les inscrits n'ont pas de tarif : le test ne prouverait rien"

    outside_demo = Project.in_hub(@hub).active.outside_demo.where(kind: "academy").pluck(:id)
    assert_equal 0, Academio::ExpectedRevenue.new(@hub, outside_demo).total_cents
  end

  # ── Le silence ─────────────────────────────────────────────────────────────

  test "la génération n'envoie ni ne met en file aucun e-mail" do
    assert_no_emails do
      assert_no_enqueued_jobs only: ActionMailer::MailDeliveryJob do
        sow_seeds
      end
    end
  end

  test "la génération ne crée aucune notification" do
    before = Notification.count
    sow_seeds
    assert_equal before, Notification.count,
      "la démo a rempli des boîtes de réception : la garde `Current.user` a sauté"
  end

  test "la génération refuse de tourner dans une session utilisateur" do
    Current.user = @user
    error = assert_raises(Demo::Seeder::Failure) { sow_seeds }
    assert_match(/Current\.user/, error.message)
    assert_equal 0, @hub.projects.demos.count
  end

  private

  # L'empreinte de tout ce que la démo peut toucher. Volontairement large : si
  # une table s'ajoute au périmètre et que le retrait l'oublie, ce test rougit
  # sans qu'on ait à y penser.
  def base_photo
    [ Project, Recording, Contact, Tool, Notification, Event, Subscription,
      Comment, Message, Todo, Todolist, ScheduleEntry, Document, Timesheet,
      Participant, ParticipantCategory, CampfireLine, Revenue, Expense,
      User, Membership, Pole ].index_with(&:count)
  end

  # LA VALEUR MÉTIER, pas un compte de lignes : le total d'heures que l'écran
  # Rapports affiche pour le hub.
  def hub_hours
    Reports::TimesheetQuery.new(user: @user, hub: @hub,
                                from: Date.current - 2.years, to: Date.current + 2.years).total_hours
  end

  def hub_turnover
    Reports::FinanceQuery.new(hub: @hub, from: Date.current - 2.years, to: Date.current + 2.years)
                         .total_revenues_cents
  end
end
