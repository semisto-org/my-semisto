require "capybara/selenium/driver"

# Chrome 158 refuse le joker `origin: "*"` de `Storage.clearDataForOrigin`
# (« InvalidArgumentError: * is not a valid URL »). Capybara 3.40.0, dernière
# version publiée, l'envoie à la fin de chaque `reset!`
# (`capybara/selenium/driver_specializations/chrome_driver.rb:54`) : TOUS les
# tests système tombaient en erreur au démontage, assertions pourtant vertes.
#
# Le correctif garde l'intention de Capybara (vider cookies et localStorage
# entre deux tests) sans le joker :
#   * cookies : `Network.clearBrowserCookies`, qui vaut pour tous les domaines ;
#   * localStorage : `Storage.clearDataForOrigin` sur l'origine réelle de la
#     page, relevée avant que `reset!` ne parte sur `about:blank`.
#
# Le jour où Capybara publie un correctif, ce fichier se supprime avec son
# `require` dans `test/application_system_test_case.rb`.
module ChromeStorageReset
  def reset!
    @last_http_origin = current_http_origin
    super
  end

  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    other_types = params[:storageTypes].to_s.split(",") - [ "cookies" ]
    return if other_types.empty? || @last_http_origin.nil?

    super(cmd, origin: @last_http_origin, storageTypes: other_types.join(","))
  end

  def current_http_origin
    return unless @browser

    uri = URI.parse(@browser.current_url.to_s)
    return unless %w[http https].include?(uri.scheme)

    "#{uri.scheme}://#{uri.host}:#{uri.port}"
  rescue StandardError
    nil
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageReset)
