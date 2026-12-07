# Email subjects (Supabase → Auth → Email Templates)

| template | subject |
|---|---|
| confirm_signup | `{{ .Token }} আপনার মেস ম্যানেজার যাচাই কোড` |
| reset_password | `{{ .Token }} password বদলানোর কোড` |
| change_email | `{{ .Token }} নতুন email যাচাই কোড` |
| reauthentication | `{{ .Token }} নিশ্চিত করার কোড` |
