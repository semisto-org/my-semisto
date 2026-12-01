require "test_helper"

class NativePathConfigurationTest < ActionDispatch::IntegrationTest
  test "the Hotwire Native path configuration is served (unauthenticated)" do
    get native_path_configuration_path
    assert_response :success
    config = JSON.parse(response.body)
    assert config["rules"].is_a?(Array)
    assert config["rules"].any? { |r| r["properties"]["context"] == "modal" }
    assert config["rules"].any? { |r| r["patterns"].include?(".*") }
  end
end
