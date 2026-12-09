# frozen_string_literal: true

# Capybara 3.40 clears the browser between system tests with the Chrome DevTools
# call Storage.clearDataForOrigin(origin: '*'), which newer Chrome versions
# (seen with 158) refuse as "not a valid URL". The test itself has passed by
# then, but it is reported as an error and cookies and local storage stay (the
# board keeps collapsed rows there). This clears them for the application's
# origin instead. Even so, a session of the test before was still there now and
# then, so open_board (pi_board_system_case.rb) clears cookies and storage itself too.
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

# While a page reloads, Chrome (seen with 156 in the pipeline) answers a call on
# an element of the old page with "unknown error: ... Node with given id does
# not belong to the document" instead of a stale element error. Capybara retries
# a stale element until its wait time is over but gives up on an unknown error,
# so a test that checked a page right after a reload failed now and then. This
# reports the error as the stale element it is.
# ponytail: test-only workaround; remove once Chrome or Selenium report it as stale.
module PiBoardDetachedNode
  def error
    error = super
    return error unless error.is_a?(Selenium::WebDriver::Error::UnknownError) &&
                        error.message.include?('does not belong to the document')

    Selenium::WebDriver::Error::StaleElementReferenceError.new(error.message)
  end
end

Selenium::WebDriver::Remote::Response.prepend(PiBoardDetachedNode)
