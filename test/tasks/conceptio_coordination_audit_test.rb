require "test_helper"
require "rake"

# ISC-951 (#1059) — QUI PORTE LE DROIT DE COORDINATION, ET DEPUIS QUAND.
#
# Élargir un droit sans pouvoir dire qui le porte, c'est ouvrir une porte sans
# regarder la pièce. Onze personnes portaient déjà le grant `conceptio` quand il
# n'ouvrait rien de plus que l'appartenance — plusieurs héritées du temps où il
# servait aussi aux étudiants du cursus.
#
# La tâche est en LECTURE SEULE, et ce banc le prouve en comptant les grants
# avant et après : le tri est un geste de Michael, pas de l'agent.
class ConceptioCoordinationAuditTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("conceptio:coordination_audit")
    @hub = hubs(:wallonie)
    @designer = users(:one)
    Membership.find_or_create_by!(user: @designer, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @designer, hub: @hub, interface: "conceptio")

    @coordinator = User.create!(email_address: "audit.coord@exemple.be", password: "password",
                                  first_name: "Colette", last_name: "Coordination")
    Membership.create!(user: @coordinator, hub: @hub, role: "member")
    InterfaceGrant.create!(user: @coordinator, hub: @hub, interface: "conceptio")

    @worksite = Project.create!(hub: @hub, name: "Beauvechain", kind: "design", creator: @designer,
                                access: "invite_only", design_phase: "detailed_design")
    @other_one = Project.create!(hub: @hub, name: "Genappe", kind: "design", creator: @designer,
                             access: "invite_only", design_phase: "offer")
    @worksite.project_memberships.find_or_create_by!(user: @designer)
  end

  def audit(env = {})
    ENV.update(env)
    task = Rake::Task["conceptio:coordination_audit"]
    task.reenable
    capture_io { task.invoke }.first
  ensure
    env.each_key { |k| ENV.delete(k) }
  end

  test "la tâche nomme chaque porteur, sa date, son statut et ce que le grant lui AJOUTE" do
    output = audit("HUB" => @hub.slug)

    assert_match @hub.name, output
    assert_match "2 chantier(s) design actif(s) ouverts par le grant", output
    assert_match "2 porteur(s) du droit de coordination", output
    assert_match @coordinator.email_address, output
    assert_match @designer.email_address, output
    assert_match "admin hub", output
    # La mesure qui compte : ce que le grant AJOUTE à cette personne. Zéro sur
    # deux, c'est quelqu'un que la coordination fait entrer partout sans qu'il
    # soit nulle part.
    assert_match "membre de 0/2 chantier(s)", output
    assert_match "membre de 1/2 chantier(s)", output
    assert_match Date.current.to_s, output
  end

  test "un chantier à la corbeille ne compte pas — il n'est ouvert à personne" do
    @other_one.update!(status: "trashed")
    assert_match "1 chantier(s) design actif(s)", audit("HUB" => @hub.slug)
  end

  test "LECTURE SEULE — la tâche ne révoque rien, ne crée rien" do
    before = [ InterfaceGrant.count, ProjectMembership.count, Project.count, Membership.count ]
    audit
    assert_equal before, [ InterfaceGrant.count, ProjectMembership.count, Project.count, Membership.count ]
  end

  test "un hub sans porteur le dit plutôt que de se taire" do
    InterfaceGrant.where(hub: hubs(:catalunya), interface: "conceptio").destroy_all
    assert_match "la lentille n'est ouverte à personne sur ce hub", audit("HUB" => hubs(:catalunya).slug)
  end
end
