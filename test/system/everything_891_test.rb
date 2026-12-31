require "application_system_test_case"

# #891 — les quatre vues de « La totale », au navigateur : ce que l'intégration
# ne peut pas dire, c'est qu'aucune ne déborde en largeur mobile.
class Everything891SystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @user.update!(full_name: "Michael Brasseur")
    @project = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)

    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    msg = Recording.compose!(bucket: @project, creator: @user, parent: board,
                             recordable: Message.new(body: "Le point de la semaine, avec un corps assez long pour être tronqué proprement dans la ligne"),
                             title: "Point météo de la semaine — préparation du chantier d'automne")
    Recording.compose!(bucket: @project, creator: @user, parent: msg,
                       recordable: Comment.new(body: "Bien noté, je m'en occupe"), title: "Comment")

    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Chantier d'automne")
    t = Recording.compose!(bucket: @project, creator: @user, parent: list,
                           recordable: Todo.new(due_on: Date.current + 3),
                           title: "Tailler les pommiers de la parcelle nord avant les gelées")
    TodoAssignment.create!(todo: t.recordable, user: @user, assigner: @user)

    vault = @project.install_tool!(kind: "vault", name: "Coffre", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: vault,
                       recordable: Document.new, title: "Compte-rendu du chantier participatif")
  end

  def capture(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{name}.png").to_s)
  end

  SCREENS = %w[messages files tasks comments].freeze

  test "les quatre vues rendent leurs éléments, et aucune ne déborde à 390 px" do
    sign_in_as @user

    SCREENS.each do |screen|
      visit send("everything_#{screen}_path", ancienne: 1)
      assert_selector "[data-testid=everything-screen][data-screen=#{screen}]", wait: SERVER_WAIT
      assert_selector "[data-testid=everything-row], [data-testid=everything-list] li", minimum: 1,
                      wait: SERVER_WAIT
      capture("891-#{screen}-desktop")

      # 900 px de haut, pas les 844 du socle : hauteur propre à ce banc,
      # conservée telle quelle au passage au `on_mobile` du socle (#1225).
      on_mobile(hauteur: 900) do |width|
        assert_equal 390, width, "l'émulation CDP a bien pris (#{screen})"
        assert page.evaluate_script(
          "document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"
        ), "#{screen} : la vue déborde horizontalement à 390 px"
        assert_equal 0, page.evaluate_script("window.scrollX"), screen
        capture("891-#{screen}-mobile")
      end
    end
  end

  test "le lanceur à quatre cartes de #772 n'a pas bougé" do
    sign_in_as @user
    visit everything_path(ancienne: 1)
    # Hors périmètre, et surtout : #891 ne doit pas défaire #772. Le lanceur
    # porte QUATRE portes — c'est ce que la refonte du 2026-08-20 a livré.
    assert_selector "[data-testid=everything-launcher]"
    SCREENS.each { |e| assert_selector "a[href='#{send("everything_#{e}_path", ancienne: 1)}']" }
  end
end
