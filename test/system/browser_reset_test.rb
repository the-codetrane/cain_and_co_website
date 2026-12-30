require "application_system_test_case"

class BrowserResetTest < ApplicationSystemTestCase
  test "resetting the session clears cookies and local storage" do
    visit about_path
    page.execute_script("localStorage.setItem('leak', '1'); document.cookie = 'leak=1; path=/'")
    assert_equal "1", page.evaluate_script("localStorage.getItem('leak')")
    assert_includes page.evaluate_script("document.cookie"), "leak=1"

    Capybara.reset_sessions!
    visit about_path

    assert_nil page.evaluate_script("localStorage.getItem('leak')")
    assert_not_includes page.evaluate_script("document.cookie"), "leak=1"
  end
end
