require "test_helper"

class EmptyCellHelperTest < ActionView::TestCase
  def read(html) = Nokogiri::HTML.fragment(html)

  test "a dash hidden from screen readers, and « non renseigné » read instead" do
    html = read(empty_cell)

    assert_equal "–", html.at_css("span[aria-hidden=true]").text
    assert_equal "non renseigné", html.at_css("span.sr-only").text
    assert_equal "text-loam-300", html.at_css("span").attr("class")
  end

  test "the reason for the empty cell picks the words" do
    assert_equal "sans objet", read(empty_cell(:not_applicable)).at_css("span.sr-only").text
    assert_equal "pas de fiche", read(empty_cell(:no_record)).at_css("span.sr-only").text
  end

  test "a string is read as is, and the tint can change" do
    html = read(empty_cell("non calculable", class_name: "text-loam-400"))

    assert_equal "non calculable", html.at_css("span.sr-only").text
    assert_equal "text-loam-400", html.at_css("span").attr("class")
  end
end
