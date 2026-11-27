# elayne-nl/tempmail-action

Create a [tempmail.nl](https://tempmail.nl/docs/api) test inbox in your workflow, or wait for a mail in it and fail the
job when its deliverability score is too low. The check writes the score, the issues and a public report link (without
the mail content) to the job summary.

```yaml
- id: inbox
  uses: elayne-nl/tempmail-action@v1
  with: { api-key: ${{ secrets.TEMPMAIL_API_KEY }} }

- run: npm run send-welcome-mail -- --to "${{ steps.inbox.outputs.address }}"

- uses: elayne-nl/tempmail-action@v1
  with:
    api-key: ${{ secrets.TEMPMAIL_API_KEY }}
    mode: check
    address: ${{ steps.inbox.outputs.address }}
    min-score: 8
```

Inputs: `api-key`, `mode` (create|check), `namespace`, `address`, `subject`, `since`, `timeout`, `min-score`,
`share`, `base-url`. Outputs: `address`, `message-id`, `score`, `report-url`. Needs curl and jq (on GitHub-hosted
runners).

MIT licensed, by Elayne B.V.
