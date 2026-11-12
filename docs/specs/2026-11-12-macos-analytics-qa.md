# macOS analytics QA

The requested QA run sends test events to the same Mixpanel project as the Release build with `traffic_type=qa`. Normal Release events use `traffic_type=production`, and normal Debug events use `traffic_type=development`.

- The QA launch script creates a disposable home for the save, preferences and analytics queue. The recorder also uses a distinct SDK instance name and a QA-only identity.
- Production reports exclude `traffic_type=qa`. Confirm delivery of the real app's startup event and verify the report with and without the exclusion.

The Release build used the production token. The QA launch wrote its save and SDK queue under the temporary home. Mixpanel Events showed `startup_result` and `app_first_ui_opened` from the final QA build. The [macOS operations board](https://mixpanel.com/project/4082636/view/4579359/app/boards#id=11646842) stores the startup report with `traffic_type Is not qa`.

## Running QA against the production project

운영 토큰이 들어간 Release 앱을 `zsh apps/macos/scripts/run-analytics-qa.sh /path/to/PokeAIlday.app`으로 실행한다. 스크립트가 임시 홈을 만들고, 앱이 별도 분석 ID와 `traffic_type=qa`를 사용한다. 운영 리포트에는 `traffic_type Is not qa` 필터를 적용한다. QA 이벤트 수신 여부는 운영 프로젝트의 Events에서 확인할 수 있다.
