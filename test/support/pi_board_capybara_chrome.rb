# frozen_string_literal: true

# Capybara 3.40 clears the browser between system tests with the Chrome DevTools
# call Storage.clearDataForOrigin(origin: '*'), which newer Chrome versions
# (seen with 158) refuse as "not a valid URL". The test itself has passed by
# then, but it is reported as an error and cookies and local storage stay (the
# board keeps collapsed rows there). This clears them for the application's
# origin instead.
# ponytail: test-only workaround; remove once Capybara clears storage without '*'.
module PiBoardCapybaraChrome
  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == 'Storage.clearDataForOrigin' && params[:origin] == '*'

    super(cmd, params.merge(origin: Capybara.app_host || Capybara.current_session.server.base_url))
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(PiBoardCapybaraChrome)
