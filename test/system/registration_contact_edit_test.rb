require "application_system_test_case"

# #1016 (ISC-852 / ISC-853) — corriger un téléphone depuis l'inscription, sans
# grant Contacto, et le retrouver sur la ligne de la liste. Captures desktop et
# mobile 390 px pour la PR.
class RegistrationContactEditTest < ApplicationSystemTestCase
  setup do
    # `two` est membre SIMPLE du hub et ne porte aucun grant de lentille.
    @user = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Stage taille douce", kind: "academy",
                               creator: @user, access: "invite_only")
    @project.project_memberships.create!(user: @user)
    @list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @contact = @hub.contacts.create!(kind: "person", first_name: "Aurore", last_name: "Florin",
                                     email: "aurore@example.com")
    @pr = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                             recordable: Participant.new(contact: @contact, status: "confirmed", source: "form",
                                                         membership_opt_in: true, terms_accepted_at: Time.current,
                                                         form_data: { "contact_name" => "Aurore Florin",
                                                                      "remarks" => "Vient en train",
                                                                      "terms" => "1" }),
                             title: @contact.display_name)
  end

  test "un coordinateur sans grant Contacto corrige le téléphone et le retrouve sur la ligne" do
    sign_in_as @user
    visit edit_participant_path(@pr)

    assert_selector "[data-testid=coordinates-form]"
    assert_no_selector "[data-testid=open-in-contacto]" # aucun lien mort sans grant
    assert_selector "[data-testid=form-answers]"
    assert_text "Vient en train"

    # `js_fill` / `js_submit` et non `fill_in` / `click` : la frappe clavier et le
    # clic headless perdent des caractères sous charge (helpers du banc, Chrome 150).
    # Ce qu'on teste ici est le comportement SERVEUR, pas le clavier.
    js_fill "contact[phone]", "0470 12 34 56"
    js_fill "contact[region]", "Namur"
    js_submit "[data-testid=coord-submit]"

    # Retour sur la fiche : la valeur corrigée est DANS le champ, pas dans le texte.
    assert_field "contact[phone]", with: "0470 12 34 56"
    assert_equal "0470 12 34 56", @contact.reload.phone
    assert_equal "Namur", @contact.region
    capture_390("registration-coordinates-edit")

    visit participant_list_path(@list)
    assert_selector "[data-testid=participant-phone]", text: "0470 12 34 56"
    assert_selector "[data-testid=participant-email]", text: "aurore@example.com"
    capture_390("registration-list-contact-line")
  end

  private

  # L'issue #1016 demande 390 px — le gabarit le plus étroit qu'on vise. Depuis
  # #1215, `MOBILE` vaut 390 et `screenshot_responsive` l'émule vraiment : cette
  # parade locale fait doublon et peut être retirée.
  def capture_390(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    [ [ :desktop, DESKTOP ], [ :mobile390, [ 390, 844 ] ] ].each do |label, size|
      page.driver.browser.manage.window.resize_to(*size)
      height = page.evaluate_script(
        "Math.max(document.body.scrollHeight, document.documentElement.scrollHeight)"
      ).to_i
      page.driver.browser.manage.window.resize_to(size[0], [ height + 100, size[1] ].max)
      page.execute_script("window.scrollTo(0, 0)")
      page.save_screenshot(dir.join("#{name}-#{label}.png").to_s)
    end
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end
end
