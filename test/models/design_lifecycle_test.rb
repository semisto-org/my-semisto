require "test_helper"

# 7b.4-V1 T5 (ISC-505, D1/D2/D3) — le cycle de vie d'un design : transitions
# gardées, phase courante dénormalisée PAR LA SPINE (web, API et import
# composent par le même chemin), gabarit de to-dos idempotent et additif.
class DesignLifecycleTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @design = Project.create!(hub: @hub, name: "Design cycle", kind: "design", creator: @user)
  end

  test "a design starts in reception and phases are guarded" do
    assert_equal "reception", @design.design_phase
    assert PhaseTransition.new(from_phase: "reception", to_phase: "offer").valid?
    assert PhaseTransition.new(from_phase: nil, to_phase: "offer").valid?
    assert_not PhaseTransition.new(from_phase: "offer", to_phase: "offer").valid?
    assert_not PhaseTransition.new(to_phase: "n'importe").valid?
  end

  test "composing a transition denormalizes the current phase — by construction (D2)" do
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: PhaseTransition.new(from_phase: "reception", to_phase: "detailed_design", note: "Devis signé"),
                       title: nil)
    assert_equal "detailed_design", @design.reload.design_phase
  end

  test "the phase template copies the template todolist named after the phase — idempotent and additive (D3)" do
    template = Project.create!(hub: @hub, name: "Gabarit design", kind: "design", creator: @user, is_template: true)
    todoset = template.install_tool!(kind: "todoset", creator: @user).root_recording
    liste = Recording.compose!(bucket: template, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Offre")
    Recording.compose!(bucket: template, creator: @user, parent: liste, recordable: Todo.new, title: "Chiffrer la palette", position: 0)
    Recording.compose!(bucket: template, creator: @user, parent: liste, recordable: Todo.new, title: "Rédiger l'offre", position: 1)

    assert @design.apply_design_phase_template!("offer", creator: @user)
    copied = @design.recordings.active.where(recordable_type: "Todolist").find_by(title: "Offre")
    assert copied, "la todolist du gabarit est copiée dans le projet"
    assert_equal [ "Chiffrer la palette", "Rédiger l'offre" ],
                 copied.children.active.where(recordable_type: "Todo").order(:position).pluck(:title)

    # Re-entrer dans la phase ne duplique rien.
    assert_not @design.apply_design_phase_template!("offer", creator: @user)
    assert_equal 1, @design.recordings.active.where(recordable_type: "Todolist", title: "Offre").count

    # Une phase sans gabarit n'invente rien.
    assert_not @design.apply_design_phase_template!("implementation", creator: @user)
  end

  test "without a design template the hook stays silent" do
    assert_not @design.apply_design_phase_template!("offer", creator: @user)
    assert_equal 0, @design.recordings.where(recordable_type: "Todolist").count
  end
end
