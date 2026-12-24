import { expect, it } from "vitest";
import { plannedSessionId, setId } from "./ids";

// The same values are checked in ios/WorkoutCore's ModelTests: the two apps must agree.
it("gives a planned session and its sets the same ids as the iOS app", async () => {
  const session = await plannedSessionId("11111111-1111-4111-8111-111111111111", 3);
  expect(session).toBe("74ea3b31-efc4-5e46-aabf-5608771e8e4b");
  expect(await setId(session, "22222222-2222-4222-8222-222222222222", 2)).toBe("374ddcb7-5ef0-5214-ad0c-f7d83d1436e9");
});
