/** Password reset is offered only when an email sender is configured. */
export function isEmailConfigured(env: any): boolean {
  return Boolean(env?.RESEND_API_KEY && env?.EMAIL_FROM);
}

export async function sendPasswordResetEmail(env: any, to: string, url: string): Promise<void> {
  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${env.RESEND_API_KEY}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: env.EMAIL_FROM,
      to: [to],
      subject: 'Reset your MyKidsTube password',
      text: `Open this link to choose a new password. It works for one hour.\n\n${url}\n\nIf you didn't ask for this, you can ignore this email.`,
    }),
  });
  if (!res.ok) throw new Error(`Email sending failed with status ${res.status}`);
}
