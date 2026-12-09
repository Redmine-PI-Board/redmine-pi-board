# frozen_string_literal: true

# The size of the browser window in the browser tests.
module PiBoardWindowSupport
  # A window whose page area is width x height px, as the window sizes of the acceptance criteria mean.
  def window_of(width, height)
    window = page.driver.browser.manage.window
    window.resize_to(width, height)
    frame = evaluate_script('[window.outerWidth - window.innerWidth, window.outerHeight - window.innerHeight]')
    window.resize_to(width + frame[0], height + frame[1]) if frame.any?(&:positive?)
  end

  # Back to the size of ApplicationSystemTestCase.
  def default_window = page.driver.browser.manage.window.resize_to(1024, 900)
end
