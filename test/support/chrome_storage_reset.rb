# Chrome 158 refuses the command Capybara 3.40 ends every test with:
#   Storage.clearDataForOrigin origin: "*"
#   => invalid argument: * is not a valid URL
# so every system test after the first errored in its reset (CI, 12 December
# 2026). Older Chromes accept it, so the call is still tried first. When it is
# refused, clear the same things another way: all cookies, and the app's own
# local storage when Capybara asked for storage to be cleared.
require "capybara/selenium/driver"

module ChromeStorageReset
  REFUSAL = "is not a valid URL".freeze

  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError => e
    raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*" && e.message.include?(REFUSAL)

    super("Network.clearBrowserCookies", {})
    types = params[:storageTypes].to_s.split(",") - [ "cookies" ]
    server = Capybara.current_session.server
    if types.any? && server
      super("Storage.clearDataForOrigin", origin: "http://#{server.host}:#{server.port}", storageTypes: types.join(","))
    end
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageReset)
