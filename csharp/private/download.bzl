"""Archive downloads that survive a dropped connection."""

def download_and_extract(ctx, attempts = 3, **kwargs):
    """Calls ctx.download_and_extract, trying again when a transfer fails.

    Bazel's downloader gives up on a body that ends early ("Premature EOF")
    without retrying, so a flaky mirror fails the whole fetch. The checksum
    is still checked on every attempt and the last one fails as usual.

    Args:
      ctx: The repository_ctx.
      attempts: How many times to try in total.
      **kwargs: Passed through to download_and_extract.
    """
    for _ in range(attempts - 1):
        if ctx.download_and_extract(allow_fail = True, **kwargs).success:
            return
    ctx.download_and_extract(**kwargs)
