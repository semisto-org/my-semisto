require "test_helper"

class EmptyCellHelperTest < ActionView::TestCase
  test "a dash hidden from screen readers, and the words they read instead" do
    html = Nokogiri::HTML.fragment(empty_cell)

    assert_equal "–", html.at_css("span[aria-hidden=true]").text
    assert_equal "non renseigné", html.at_css("span.sr-only").text
    assert_equal "text-loam-300", html.at_css("span").attr("class")
  end

  test "another label and another tint when the cell means something else" do
    html = Nokogiri::HTML.fragment(empty_cell("non calculable", class_name: "text-loam-400"))

    assert_equal "non calculable", html.at_css("span.sr-only").text
    assert_equal "text-loam-400", html.at_css("span").attr("class")
  end
end
