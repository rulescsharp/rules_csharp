"""Toolchain definitions and repository rules for rules_csharp."""

load(
    "@bazel_tools//tools/build_defs/repo:utils.bzl",
    "read_netrc",
    "read_user_netrc",
    "use_netrc",
)

# Where Microsoft publishes the SDK archives, as `{base}/Sdk/{version}/{archive}`.
DEFAULT_SDK_BASE = "https://builds.dotnet.microsoft.com/dotnet"

def sdk_archive_urls(version, rid, archive_ext, mirrors = [], url_templates = [], use_public_sources = True):
    """Returns the URLs to try for an SDK archive, mirrors first.

    Args:
      version: The SDK version, such as `10.0.100`.
      rid: The runtime identifier of the archive, such as `linux-x64`.
      archive_ext: `tar.gz` or `zip`.
      mirrors: Mirror base URLs, without a trailing slash.
      url_templates: Templates with `{mirror}`, `{version}`, `{archive}` and `{rid}`, expanded for each mirror.
      use_public_sources: Whether to end with Microsoft's download host.

    Returns:
      The list of candidate URLs.
    """
    archive = "dotnet-sdk-{}-{}.{}".format(version, rid, archive_ext)
    urls = [
        tmpl.format(archive = archive, mirror = base, rid = rid, version = version)
        for base in mirrors
        for tmpl in url_templates
    ]
    if use_public_sources:
        urls.append("{}/Sdk/{}/{}".format(DEFAULT_SDK_BASE, version, archive))
    return urls

def ref_pack_artifact(version, pack, sdk_checksums = {}):
    """Returns `(pack_version, nupkg, digest)` for a targeting pack of an SDK version.

    Checks built-in `DOTNET_REF_PACKS[version]` first (taking precedence over
    `sdk_checksums` band pins), then `sdk_checksums` for a matching
    `<pack>.<major.minor>.*.nupkg` entry (case-insensitive). Fails if neither pins it.
    """
    if version in DOTNET_REF_PACKS:
        pack_version = DOTNET_REF_PACKS[version]["version"]
        return pack_version, "{}.{}.nupkg".format(pack.lower(), pack_version), DOTNET_REF_PACKS[version][pack]
    major_minor = ".".join(version.split(".")[:2])
    prefix = "{}.{}.".format(pack.lower(), major_minor)
    matches = sorted([
        (k, v)
        for k, v in sdk_checksums.items()
        if k.lower().startswith(prefix) and k.lower().endswith(".nupkg")
    ])
    if len(matches) > 1:
        fail("Multiple {} entries in sdk_checksums for .NET {}: {}".format(
            pack,
            major_minor,
            ", ".join([k for k, _ in matches]),
        ))
    if matches:
        key, digest = matches[0]
        pack_version = key[len(pack) + 1:-len(".nupkg")]
        return pack_version, "{}.{}.nupkg".format(pack.lower(), pack_version.lower()), digest
    fail("No checksum for {} of .NET SDK {}. Add {}.<pack version>.nupkg to sdk_checksums on the csharp.toolchain tag.".format(
        pack,
        version,
        pack.lower(),
    ))

# SRI integrity of each built-in SDK archive, by version and runtime identifier.
DOTNET_ARTIFACTS = {
    "8.0.403": {
        "linux-arm64": "sha256-5rU53mNLXEDYZjHl41SIr22+aCIp42c3UmHGNa1ejLA=",
        "linux-x64": "sha256-98MfE5dESquRr7742KRuNlMUQ/rO1g+p1AcM8VqBslY=",
        "osx-arm64": "sha256-8iVXW0Sx9JrMDFi+kq0/T/bnuPT0NJeUR4wrJtdRywU=",
        "osx-x64": "sha256-dMsEfqhP1xfQN5a0nmry4Z5Y2Xb65hVxCYURBs/pnF4=",
        "win-arm64": "sha256-+u8yOF3FOLUuvLJ+gIsoRk8G1H95p4GJo9w+0/aSgrk=",
        "win-x64": "sha256-xFlVCj3Hfjoq821b+INnRmA/cvyg5sFCy/JT1LwfC8c=",
    },
    "8.0.428": {
        "linux-arm64": "sha512-vMEAkeQEuq7AHVOL6L1xJaM6gzhZSmp5WxA2EorOdHpFDT8UgvFiELan7pN7kRSIZ2EJFW7CyQXOMQMLrbGw8g==",
        "linux-x64": "sha512-MyEruZor8AOXPUEQbH6P6UIIoSlY/2AdSkdr43lAPIWn3JGDpuxk37RN7XECllvgnzWt0XWOaOklG654kde3vw==",
        "osx-arm64": "sha512-wpMM5jY0FxZRQuVhCZLfFDCxz5P0tawxAn2mEaa8CJpz5wYu7QIAvj5KMtuJOpLIb8J4FqU1IeWwQar7oKoSFQ==",
        "osx-x64": "sha512-Jzv8ofW1AZ1NvsR9zjVD6+glUQk04vuG9UM8oy4GkKgkJh0eVhqdMUC4+AYEjcGigMl5BY3gqWbBrMZyq/fAuw==",
        "win-arm64": "sha512-kJQ35gAb3TtfmloJFPmQwWX1aHVwQwRCYx3qh3Xdv15vs+t4QMu7qvANSDCiBdG+aPTgSNS7U07FoDztD0uD+Q==",
        "win-x64": "sha512-zOHcXPssW3Pd2dNlj2AJ3rhb46WNvsRKbf45ELsysEStL8a7KMd63tcMcycKIE0gf+eQ3Lgv/KbHtCwTNbUcIQ==",
    },
    "9.0.200": {
        "linux-arm64": "sha256-MmYEWpuKU2LcoOFIomM4XprpSSDW8vVoAq0tWZaYi6s=",
        "linux-x64": "sha256-wHKBoKu9LDIA5w/JTTdLrq37tDycP+kMYDglNVW4QzU=",
        "osx-arm64": "sha256-Pz7z60V/QIUozjYkwQg6NdMtMKQ+Vw4uzbXyGIw6NXY=",
        "osx-x64": "sha256-nHHaP/zJviknMHLK44J8Aci4FCr2oTIvyODhHAky0sQ=",
        "win-arm64": "sha256-o/4ACtdnOFPRawI/SKiPgds8Of1Mo0UToHgjkMBpQVY=",
        "win-x64": "sha256-5JPKfoBRdyyrR6++1TgbVe1QAZ0ET5ERyEv26DAGLYg=",
    },
    "9.0.321": {
        "linux-arm64": "sha512-W0fl+FxYQdHRiaJk4TOGDXQwf0hTcjKgOsO9OdK6QUE6h78n16dFeeF110VpMsCEFxgQPWnh689lOc9GPA8U7w==",
        "linux-x64": "sha512-YSuujpC+bmm2W5BGR7iKKNDYxNee1LII2f36Yas0vlfm/QGKtGw4l9wIqtIDOAEw5q8+dI90KgmqEfjxicq36A==",
        "osx-arm64": "sha512-K0//Wocs4hT/vhwAG4iauRo3yMVJWa2zfX8g9sssTDAxbjkmvPu5XlbNxUGrA5PsxVufBwCyTyQwVswYbzgIEg==",
        "osx-x64": "sha512-dCRqIkO6l1qYrhmpXehrmjHmVNfW38K+dGTs8RUdO90vySWt1OHjW9yCmsr/lSkSwsqBMnXjxSyfATu1dbheWg==",
        "win-arm64": "sha512-Ygjze7IofbloUvVq1Yl86Ui9NCmiJiIrwZaCNPKnuYF4caIxxrD7XOJx3WSr5PJqBg65V09vd1JdpV4eiyKyjw==",
        "win-x64": "sha512-utSBiSe4DPg2w7WGXl6cvHfCu+5oz89RMHot3mRFRnGeiKd+v5Zku8sYSKDWBthiaYKvEXsVc0S2xdqTNp8c8w==",
    },
    "10.0.100": {
        "linux-arm64": "sha256-tkJa7vYAmi1Ce/YAos0C+d1qxgjmutAh/S+C9oWRR5M=",
        "linux-x64": "sha256-qWMcxr+tDvFnODrGVLVCVLrZWm+0tvQwn6ePVYBV5jc=",
        "osx-arm64": "sha256-cbOBXvjYOmu+v4YnpWY5YAGT8i1OpqbeL3GFXEs+Y/0=",
        "osx-x64": "sha256-2P1uPy45PK0wB5TUOuJtAfnbMTVslTgbz7nT1/ZtGH4=",
        "win-arm64": "sha256-PXw7FowooI9lA8+uH+erha6R+EfNvTjna7SKyxbDW2o=",
        "win-x64": "sha256-zgm2BjfFJaXM0zaJYtyTbfEBQdOX4wX1QGMY9h2mZwk=",
    },
    "10.0.115": {
        "linux-arm64": "sha512-PS/GGjkT47pl8cYYjwoZPFjrIZwx/dGaDQerL07GY/w8UzjtM4KUG6xF9mbGybWNkIKnRkIjJE48pLGCldFkoA==",
        "linux-x64": "sha512-Ab8EjPBJWnzna+B7liPThcnZ8XIjfQJn3tJcMfSxlgTXTx0yjQ7l/mvPsjyyDEH7ByybhPzmWCwg7bHj2T6gEg==",
        "osx-arm64": "sha512-om4EkynKLgkSiCu10tI0K3jeibQDA99Gokl3R0WiZanv8F5PNOaGmitht8j8YoLpPQBtEE9pQz4gjcjHyXkeHQ==",
        "osx-x64": "sha512-GTWqAqUrFgRZbAo2OB3IdzMIb8ilk1dI0QvH/lg8k66joW64BubVRFPq4gLIKybO7CxbOcTHGmdN3aDRI0OYxA==",
        "win-arm64": "sha512-N5EpxtCbCwwp08gka5PNPFDStnGYnVD32oC31/RppGtFZ1AFgldXfgsyq44zkvFAOEAMyqfV+Vw+yyc4EAk/Xg==",
        "win-x64": "sha512-+VR+0hnHuwhgOtwe6ovZLyGgK2hN1AiBMfic7eZ3MmvPqElgoCfQHgxRCR6vJ9T0GqOKUf8Vq8JxwQJbxd8Zjg==",
    },
    "10.0.116": {
        "linux-arm64": "sha512-Ez45QJ78sCgGoD5iTc2rShVIFK3fDVr5xAT9Z/Ve4nVWMhNLfdU8YVPXHfXkfdStc3EIYsjQoo+KvA/C5whEqA==",
        "linux-x64": "sha512-izOKdTk9Tj0bD72QMNrP5qTGcBySP5c0uS6HFr1EypXc+MDpJ4pJULQpXVHS0c4JAJ6fv9xcuzI28eKna49OEg==",
        "osx-arm64": "sha512-j2oBBJx8A7xjyfh5STUml00N5aQPVfL7ugAYm96rLYOQoCKidWp0RXDjEFb4GuhI8G5iF+frqFxGx6PcJVrLxA==",
        "osx-x64": "sha512-BJfWADtVCGh+IJrnfccRXh1jfMpg2zIi7RcKWfhVLgIeoj/txyV/bktFfkgGECTo6UvtTmMMwBPAKiXiwsiqmQ==",
        "win-arm64": "sha512-BCeAdcvXNyw/gnKNzH0dwRvny63EIkt9gNL2lNl8P0L00slbZqP4S1f6eI9ofnftm95nXTPQ9GzeRWncQWIlBA==",
        "win-x64": "sha512-MPC8wW2GUr8yTYASqGjezxGh9D2pmSVo1tmzYt3GXDsb0+1fkXVtlMhQeO5JED7m9wVP6Qydlhy2wuPF7o4/3w==",
    },
    "11.0.100": {
        "linux-arm64": "sha512-z6JIuxN3YG6GhgL7W01m+ha3VGFWWTk30ZgvfyFC5t7XbXHEom79q5n4fEarQMPGcqsbV+9/olRJ7+WxQKVa9A==",
        "linux-x64": "sha512-G+ycyi7GibHoAkW4TytTyUQdGqbazPLOsnSQdov/qVlU+lhb0nXe8xBp2HTVQ9m6nmWR/preLb2fNOxcD9AFDA==",
        "osx-arm64": "sha512-bIl44KjySgS2mlOf4p7fDGjjJH5G4kr7SSDuR54s4SVrF/3wYm+INbnHQ3hMCLQOyyWr3Y3Un8mdBA2vHdtN4g==",
        "osx-x64": "sha512-jpyINcTR7Y4wRfGgDlgxsCj7CQFh0ay+tuiyaILLeD/xirBPR4E0v1G1OPK+y7+ZlzfBjxfFaO83+5SpGgPWpQ==",
        "win-arm64": "sha512-gEb5QKcMV0KMCacyyeYYk5rxaVsGy6gPxTbi0tIwOc3J7tMUGTqqI6sgCWSAqp4ibZ9f0WbqQ1cYXzC6MeN/eg==",
        "win-x64": "sha512-XN2RIshIc/CQA4VI6+ikeG5cUKaxuXksosbauC/XSg1/HWzfWefc0l5JA91E83r11+1z7NO8pNDM6Ui1VyRSww==",
    },
    "11.0.101": {
        "linux-arm64": "sha512-y40jUs1yns/b933w9PzTUwSRO/SmrURsB6g7iBkKUeyVpkM3LeylHl1a4kp+U580fa77f4s6INr3yE19aEfefg==",
        "linux-x64": "sha512-KVwO+EArxEVXr8o+xQKq5c/w/TsDEeOqYXsVsE1TRr7AOQEsEJ/CfxFqtNsrlvOvCEbXKzjfxf19GqLA/C1sBg==",
        "osx-arm64": "sha512-FxV/VjB98GiPbJ/A0e95BCiLfGG2GgXHzQRgVqoiumQhq0svjdmtW6unpCkugPSpLg8CjGxXti1oU9KFtf370Q==",
        "osx-x64": "sha512-DMKtBOH2exfygMnLW3uze68xD5IkbuTxk3gElz8sK4gKQZild3MxyDzVZSIwI9n4LEQL/ZTbWZzsnXUG9hJj6A==",
        "win-arm64": "sha512-ltT1Az/IMfMeZdTPhED0IEGakFueSTxt60dOkBG4p6gO1noXGmVcGrVSn2L3AMhwk3k4YJyh6Mp8n6RLCYDp1A==",
        "win-x64": "sha512-mQr3USTVBzKmqUVc74Pta9zLR+RqCuxVjN3rzHdn77fi2E4UZNvxT5ND0A+77iSrQ9OoK+B1Lgc2EDpr5z14jw==",
    },
}

# The targeting packs each built-in SDK bundles, as nuget.org publishes them: their version and the SRI
# integrity of each nupkg. They hold no RID, so every target platform compiles against the same download.
DOTNET_REF_PACKS = {
    "8.0.403": {
        "version": "8.0.10",
        "Microsoft.AspNetCore.App.Ref": "sha512-jTH9mOX8W/5tZiOc2PUFxyePfG2PrkLbzfQc56BKUdPMz0HVnh4NI8XzzXXVb8xuBsi3vt99IKxAAJ7rjxvkoA==",
        "Microsoft.NETCore.App.Ref": "sha512-62Hc/ZoMyaMlUfO2WLhRIZYCbcfqo7ArXMIwevBwDf0wW+aceaSD11iS601gBcGwp/Q1Hz/ZCTUfeYvyYeSNoA==",
    },
    "8.0.428": {
        "version": "8.0.34",
        "Microsoft.AspNetCore.App.Ref": "sha512-U8ra1o/i+Sfb3QF30/f5MKfc7UVymmkhUd67UDxdx2cqZdMrX4mKS7ongx3mbRQmlX1YNnyUaW9IOtje/YTumw==",
        "Microsoft.NETCore.App.Ref": "sha512-QLps42KPNzKF1BPqXDJmCsUlImQbvXOs4J9ZaKJPAOGaH3Js0MCalnq213Hu93+meiiIu1GnajfDJb9EYOkBZg==",
    },
    "9.0.200": {
        "version": "9.0.2",
        "Microsoft.AspNetCore.App.Ref": "sha512-5UdlvQgLHbSf3jWNIQsIgQXX8bpLPwT7Ula86VPEKYTNsxzati7wSst3w84cafWrQMIGkVrOWdhAbQWBM0LAFQ==",
        "Microsoft.NETCore.App.Ref": "sha512-Vj3zAxAV4RbAOv84QgWXFWfAPD2899tCGxAWYoeA4lbK/+piihilqglICYNUOUaOpWZk9lp1JH8YqzvUGL8gSg==",
    },
    "9.0.321": {
        "version": "9.0.23",
        "Microsoft.AspNetCore.App.Ref": "sha512-tTUJLRivsRqJGITvyAYp732ZU5byuuaFOx4dbfl8sOpIkCvUckkpjL+occOQmeTVOMo0PIjE18biHqDdewwETg==",
        "Microsoft.NETCore.App.Ref": "sha512-+Ry23+CwUQr6X/qIST4CXk5gqyvHInI/MSX1oqWAF0cwHcxiZN8uJqBYwgD3JytVDw4ToAqkV4G3FwXTe55YwA==",
    },
    "10.0.100": {
        "version": "10.0.0",
        "Microsoft.AspNetCore.App.Ref": "sha512-HcTzMfT74z2wx5virCUA8AgviXAfP9LO3ToUmCIg9AMGK4ohrUwhfQWHK4EE2egpEk1jKvDe1ZPPlX9csgCMlw==",
        "Microsoft.NETCore.App.Ref": "sha512-DM2V40+lgsHLg7cUd7TWxRhdSwb5HgpHzImq4npVg3hAyh6xwKAZ9j/y+3nWG0qSLHc3t5FVLeR4bJO0PN3tsA==",
    },
    "10.0.115": {
        "version": "10.0.15",
        "Microsoft.AspNetCore.App.Ref": "sha512-scmS5owAPL7EYn5egcNtAU4AbuMFmOCkpf26W9m2GRgosPd6bL1KurB4jRADbfc0jOeBjuII6oxK3/EnOUBstA==",
        "Microsoft.NETCore.App.Ref": "sha512-fS+R/OlE7AEqsnQ5FzHYUAR5dw4l3jF4eXpmk8dCCas0BFRd4LNlpzZ4BYcLoOOY3IM7JuEoF/1gwdgr8rfF8Q==",
    },
    "10.0.116": {
        "version": "10.0.16",
        "Microsoft.AspNetCore.App.Ref": "sha512-rmDeWxsb2OQX0CIfeXL5cOalx/+F/PoqXWYSSabTw2vxu7vyjNtykv8HG/hijUUnfBGsGN3DZTx3MJ3Xbd92UQ==",
        "Microsoft.NETCore.App.Ref": "sha512-gVSGLyRMhdayfRvriGy6DGbdVdc3Bq9wMxCfPglAB61BrU37o6bMCOU1W7BE2Dx+waK9oQ/GLXG9fTx/WtK1YA==",
    },
    "11.0.100": {
        "version": "11.0.0",
        "Microsoft.AspNetCore.App.Ref": "sha512-T9BWMgotaWwAXEEVKvh+5ShetSaGVkGPnb9KTSJn12kOy7fsta1S/l99min5DOeeTdXQnz0M1CwoVwHS1iWBCA==",
        "Microsoft.NETCore.App.Ref": "sha512-ayOUxbNOZF/+5LIvk+x4a1MVWzezfT21L51sUNjrSPXI9hXyy1RhHGvnzzsFCaY2fcT++B7sXjY2mRtf/GFz9A==",
    },
    "11.0.101": {
        "version": "11.0.1",
        "Microsoft.AspNetCore.App.Ref": "sha512-B41XvJ3HglXA2bUhxXNryUWo5wiJwVkwfPNdwKFwNb7lZd5CdVVoeADlkVRnKUoSnS8vcyr1n5BblMr6soGpuQ==",
        "Microsoft.NETCore.App.Ref": "sha512-auJEd70aJB8bbIUgYwEI4W215FRAcOTIBVTzvF99oao8F+VODo6uFk8EO9kI2iw1tPs64AsvkJ+TSYOTzcW8pA==",
    },
}

# What a built-in SDK's apps run on, per runtime identifier, from builds.dotnet.microsoft.com and nuget.org: the
# ASP.NET Core runtime archive (dotnet, host/fxr and the shared frameworks of the version the SDK bundles) and the
# Microsoft.NETCore.App.Host nupkg with the apphost, each as an SRI integrity. A cross build needs only these for its target.
DOTNET_RUNTIME_PACKS = {
    "8.0.428": {
        "version": "8.0.34",
        "aspnetcore-runtime": {
            "linux-arm64": "sha512-NHwL8eXB5QDBWn5Fvd0velSuoZZbCq4Yel8PIUg+Nl2Nyt0cYWaRa8yIVh71moCLCeDA6MqJTm+UbfC6Zo+5Lg==",
            "linux-x64": "sha512-7PWxTYp+wyo2YvEx50xA+QA1NOmLJMaCwHwNaPZT0I+x1nybNJfv3T0nkBecvtqfyAsfiHNpZEEXGdlP6tqVMw==",
            "osx-arm64": "sha512-EADCbJvmVeEkZ4Vp5TmCyEF1lJyvc9o1FLI+1f05/o/QZn1AEkxlC2uXaYwmS9NMhFAFX3NPuigPD7lDtBc6CQ==",
            "osx-x64": "sha512-L31uD6b7sdLbeAip2YQ02vCJ/sZUbObd6ox8udrOwVkWRpzzNSE/JOyQYqYcXUM2HUngIGMf1eHjIS2N74D6pg==",
            "win-arm64": "sha512-zzygUMiazMh4V/walR776QmiCpGZ4xAyI0/tOC0L8jGHob9vKxCuuR+NuxhDcDbEpNl8PWUyiRT7Zp4qi1sEyQ==",
            "win-x64": "sha512-wZ9VYv//Tcv0eB6F0NRgHX1bVXvb3D697u7wyH9aH2B1y4tH0jDThZGDCUQLwSOHtwtZUwW0ktxNcb1Ax7F7AQ==",
        },
        "Microsoft.NETCore.App.Host": {
            "linux-arm64": "sha512-DtVYmb1Kj/hecIVDiaYiD6RgFwalgvTnUuoyAmhhsaL1cDgSC8K183VeJHKc1tbWeMvM2pP2Wymst7p4nJQNWw==",
            "linux-x64": "sha512-5KWYsmss0Mof30sjjCiNrN8tKM61+aSU0Qt+nQZ9a6W4TKymTOohO82N8vPawMoKMhEWHe32ConIwhT2EO89+Q==",
            "osx-arm64": "sha512-FPf5y0ncSURlTDO4W2HZub669PsAedyVgZHhQnTgaQXtxUJUmZjs8/wmYoCy8TLSWA47AZ7WuxDNPpQKxLZnXg==",
            "osx-x64": "sha512-R5DjILTLRVjc3IkUYtCIu9pYLFLbIxqesjDNSD8s0gWFQbth2dRRV1uqVigcrImzspp5wLNuXc2gBm9iK/Z7dw==",
            "win-arm64": "sha512-9Sx971IXZUAp6a906c810WClq1O/cTZXejMkIYbix2EjJ6NguDieY2c4ejNwfzw32Cmzo0mfxoQ0lznUOkEmsw==",
            "win-x64": "sha512-LL28BkGTJlcDiyoGmG1hWlmq077vOA874a4LVmwpLVXGTwDRujrY1dRx59y6AyEtvguv9wO2uLA9o9AWyfkBBA==",
        },
    },
    "9.0.321": {
        "version": "9.0.23",
        "aspnetcore-runtime": {
            "linux-arm64": "sha512-7aDWpcWAGfgyhPQossDRXHaJ+xQcRS9Y8wrcsENm6+SZpZlgAMbNH3tJeZiejiZx7dysCpDYYyOmKEjdbGgbCw==",
            "linux-x64": "sha512-1PXS48cpbDc2gX29ObSUKoqKshNwMoVjifUz6TyUJ1sR4ga1gPPS4n36Lav5al7H6526kSD5ehKF5t9UOHSyGw==",
            "osx-arm64": "sha512-Zl60+a7lkpjw8ihS2HjMOv4oub31wD/T+v3nzeZUpV0MPgJi/RK1jh0E1upRTosjIZCVcEB+Rl9H3gd+hPCa/Q==",
            "osx-x64": "sha512-L5+WAOW+6scdYQGpoMII9dlkMW3jLk0VNmvGE8mF1VjwtOESHDxLO7w242N8/zVG3JfIG/ANxAy54Cyj87mDyg==",
            "win-arm64": "sha512-F4AIulm1C9w54ar8m3sCpbcI5vee/7p2MX1kRi2M+UYypgUzfJb9MvLjbheKiY6i+erzTKrX9RdD19ehX1JcEA==",
            "win-x64": "sha512-OG4CBTIaey1C+cYnCU7ajJlovz2HAlLh945EObleu1ZbQ22vwLIJFonu+EXHdbkhFQD/SyEH5/lsOponoTYwhA==",
        },
        "Microsoft.NETCore.App.Host": {
            "linux-arm64": "sha512-bSDoS/I3TtLATaVPTGU1g0V2pUHwvNArXth/RW5LWkW8t66CbWsaBXOLDp5QN0l1uv0Y6AD03Lo5fM0DwdooZw==",
            "linux-x64": "sha512-5401zjNq7VzTp2aha3id+7dLVCjtKlM+J2PPBkelpHtht3ojKoHqpePfwLFAntD14WNm3O8UavpfoT7CsZnFyA==",
            "osx-arm64": "sha512-RNBmcbeTBlsMd+gUOlPbzN/3p7Nq5PqK2/sFV7pO/GIROcAwvqT6RQCsFVhp3LWXGeE6v+1xS0KoIcric/fenA==",
            "osx-x64": "sha512-+Q5wU7ZN/M73gGKsvtwpor+dbkcxJOM/n3NFYgXbjdLoA3RZActTpSS2tdZzizMx+9CiXS/gfOfelsINRuas1g==",
            "win-arm64": "sha512-hxhwmsuRBzX8V7ttcNa/v1kKEbTV5NRJdie8vmpa7wTL83YTSHpRDx+cbvTTkV9fMyTui3pYMmsCHrYjhPsrKg==",
            "win-x64": "sha512-v4V/Bnqahcar4q3WPmfPpr+rReBkcfAo3Wp7zRcnEvjohBxtxZ8tdTcBN5welrMMTvQabFlg6CRqjYUeWa5ueQ==",
        },
    },
    "10.0.115": {
        "version": "10.0.15",
        "aspnetcore-runtime": {
            "linux-arm64": "sha512-HYKmgihxwOdQ0tPTubJ2V9JKIIPrmZwveLObDNEIYheMssbSH5QVec1SG69XOKeNM3jldUxYlak9dUYTXrQOxg==",
            "linux-x64": "sha512-cEdRxtZxtyCTWhiEno8QzbaThUnpzyVJMFDryDipXrXLHKqZNtLtrjuFxZdXeO2SbptzbjolgthhQRurujIpww==",
            "osx-arm64": "sha512-aLjSAb4S49j4vZ47D1m1AJf7Og01svWZomm7Ju111bfDwArs0PxZebwiRVlVC2lKvgR9T5Ysy1i1DphfB+39cg==",
            "osx-x64": "sha512-WYGj/kMoWwJ3RY27M+xsPNtWH23jfvfMLRWjtcLWCGJYhxJMx/MbrkEqN7PMRD/odnFtgJ84mD+RJNK14zTHww==",
            "win-arm64": "sha512-aaKYJI4I5ZAlYLmCwEdoN+E1pFUHg5W2CnC+x+9fRqf9PK2g2YFGPpwIZoupO4AtqDButsoef9r/U6j8TZ6piA==",
            "win-x64": "sha512-jyRqseKynrL71vpYWFzJHywgxtrLkqonWc1JuQzIkBzwQGaei0f0HbItm8Y++sWhM+/tJHhzQqO/yt4huHpRww==",
        },
        "Microsoft.NETCore.App.Host": {
            "linux-arm64": "sha512-NdFrCsJT3SoSvAafvCKq624GY+0ZeEbJUUANETisZt2LNzp4UNhkr2fJSleKq42JN2ZGT76A4p7Da7T7BbmLpg==",
            "linux-x64": "sha512-u2aoKAq4ibayYLDoa48qERtNo6bQZxVNr+DCj9PSa25nsXBVzbNxnyRbQWcZrdAGXe9j849vTxhqBlKhrzUrTA==",
            "osx-arm64": "sha512-J8TsmON3LmqJhoazQ3ru6DcD3XMOvVT2uMCDRjoDYwIbgFOgTyJKDffJwUMhOJ9TA+UGvrXBMF08og/yC5BCgQ==",
            "osx-x64": "sha512-n9c7GRq+Zv91X8FMul/ZG+jlI/sN7ibL2S3DREQPeR9X54NOHZTWxY2tJX8Ik6Vc9sYTNAhsazFQVbhXyK+W9Q==",
            "win-arm64": "sha512-5XLmA4VF93j8Gvtnh8P/Q9E24qAX7+rh4k2trsejbHuW6PkvxEzjnoZew3lv4+vRM345kkoEvTWbgMSM9+Rx7Q==",
            "win-x64": "sha512-V8gSxJdJ3p167B4PbNNJyTckE89iv74T4adJmX1V3d+Ko8HmXVLZxCoYJeNjO5mER9wmG83OVoFzKGGwPe772A==",
        },
    },
    "10.0.116": {
        "version": "10.0.16",
        "aspnetcore-runtime": {
            "linux-arm64": "sha512-j3ttM1Dpxzh/pV3I3rGcinl0YnFNODQ/AW72w4jMeMOLyfxd+l4xfyCY3NlopD3ReS39zfJdKb0Vh+ax+9PQ9g==",
            "linux-x64": "sha512-g7P7XHMNEY49/COz7DvFKzNAv3k6c+0WweTRX8i6+F6+S01S9cotxULdpnpVwGC8iREgS6LzIX1LZEuWbPGqcg==",
            "osx-arm64": "sha512-TkGHeocVjLKGfeQ4InRxoa/Nyz5+wELYnUWLXgs1GR9pQ0a+f/hdysMcvQ3GRnq6I4HBi4b5uH6ZyVbbQO+E6g==",
            "osx-x64": "sha512-fu9wHbzFr2CT5YN129NpBQxeU+Pjq0psj6xgnR2LuM+OycUlB02vtY/H0NCCm73fQKZE6WsWtzpCArLMgK+7ug==",
            "win-arm64": "sha512-+riV5rfuyf0MCao97x0POReGSCV7lkECakljJJIpMJ+waBwAFqO/hRTxVtxJLfo5d07EnrMpXBm5JG6pRFQAyQ==",
            "win-x64": "sha512-8mkGfVwGKCW2/eigmP4ERUgn3DP2GlUyFFJrQ2GZ1xfdgA5gHkw1fetJZiYUzjChzH6Am20S7g5si6z5S+tsjw==",
        },
        "Microsoft.NETCore.App.Host": {
            "linux-arm64": "sha512-0NGDIEI+AAHlKlw244p1nUcI6rWLaFbglVZ9qqcKxv8i4Glbzx9ZtombY0l5QOdjk62Kc9F8ZEkGCv55grjcQw==",
            "linux-x64": "sha512-EvWqpeBho5XLXDrTkxNO4T1op5wJi/cYjbPAKzVOlmAajPOzBMfHOFjyH2dk30FmqO1axFeUmLWhRe6mSY+2wg==",
            "osx-arm64": "sha512-xRj/fvYazGsnjnSfp9rx1xus/cL2rXuCofUZejklymOFftV9YzowWzmf3K/8i1LQqLY6DpIs6JnKNqwt93O3qg==",
            "osx-x64": "sha512-RM80CDHPiB5tY0ztKq7h9W7KaXHHvNu/8mUJx7QeaKJNzS+mSAAIINMEZzFS2D2WHOgQrE2wo+axg6onvU3KxQ==",
            "win-arm64": "sha512-egQ5BxaVWQ3Z6dl7CLnTL/+lewNA3YmHppdlNT/B9libMjglYB0dhTilwY8MCaBBPE3+5xMPCkNyB9DdigqLtg==",
            "win-x64": "sha512-FA8DSWVEJ9Skq8/aHvJjddf8/yeOthgNK0EO82vMq+y9vr7hlLAD8ZA3Nw6IQU0kyWF2aLfo2yt9eZL/U3IvZA==",
        },
    },
    "11.0.100": {
        "version": "11.0.0",
        "aspnetcore-runtime": {
            "linux-arm64": "sha512-EaYlxaFmJ8+zAXlWcPPuId60Cw0fFqykASUbO1qxAgXLXvhM2qJyWk5qmmJ+y57lgjGLdggVA5df7auITvfqSA==",
            "linux-x64": "sha512-T5TWWnxTS4LSUVPhx0DRqH2by8kYeTXWn7FPnd5fsoTmkwK94/4oGP+W6awMYtQ4Wqpo2Pbzy2ACqjnIWaJS8w==",
            "osx-arm64": "sha512-YC0BTRu8YnfUr8kqau4RwuqRdzlmmL6RuwHMuwQMqgq+jAaQuSq6vrCdZ6DrYgHCfiBq4kJRp3siyu7CcwyVbw==",
            "osx-x64": "sha512-zWNOAeqnJ1I+7JEzcGaDESGqtKoly+rTEab8C6A+o00hOLHYADgYO2xYRtNjk2Jr/6Xqa4hSabcrTBEKU6+U1w==",
            "win-arm64": "sha512-KVhFORhJadnAe0wt5T3wNxKC+bZPo97VZwx7K4AnpAGT124uc5xr73RLt2pcSLIJHh0mXg9X90slaGTqei1IKg==",
            "win-x64": "sha512-3pZ2PWgcpy8L7GdH2Ja/vn/5tyA8xa21WweEfR+IE1rS+n4zU6XGtnJAVFqZG+I3gdUoD06lVFvSYclp6dARsA==",
        },
        "Microsoft.NETCore.App.Host": {
            "linux-arm64": "sha512-toxKEygvaPBAhMGIX5+yy9HsrVV5mbqJq2xlfJWs7DiFtqH1xBWlTdfdfHAyLZQkBr2WBYSpp4QDlmYQA/kWpg==",
            "linux-x64": "sha512-p9VMbSVN0vWAf1oj+NTm2Yuki5lU+7evJplPeiZ2C89B12L6Y2JrTAdzvETFKFzHPxn/4cRmy5tI4tJ/Ed5hbA==",
            "osx-arm64": "sha512-kPhRg+jIzNe2EktJ+SaJ9pxAG3yxx0CiFjfPJMdhsbOv0ulhVBw6YLXN87LSjxX8KijJPJC64lYEcj87BPi7yg==",
            "osx-x64": "sha512-ii0Rt6Vp8ZGrb6CdVU9BrSCWEB2AQzV51zvXS/PRVzS8Te2NcQ2WV7LFv/hn3mn9Oz3mLqnLLEK4pWX4LVWU/w==",
            "win-arm64": "sha512-gT3WiR0ggF8wtTOG7IQNXcCUUA92Y8XKKSj721nRUN3wjuTiWrXa+BeaOT6oiFA5qAe9SWkD2bCnhTddbFgpAA==",
            "win-x64": "sha512-7Lo4roW0o2e3SlN2SkKRUvpYv2ibVid0vgNGFylLpGjNSwAwGR/Fe50uvqdtSF1TdKXMOut9P88Z3nTltRAL7g==",
        },
    },
    "11.0.101": {
        "version": "11.0.1",
        "aspnetcore-runtime": {
            "linux-arm64": "sha512-brMDIMLf7tkR8EIb3ebTO59q4bF28pa954kyMWZE+wnzI1+LCQkQ6W+UOFGjgIn/Ar7tf7iPW+C/+qFzQdulTA==",
            "linux-x64": "sha512-3QIJJH1NBQLnKkGkvuhGbreODCaE2f4kfBy2QD2fbwH7KJFppm18tKwm8KyguIuYcgQni1utpiBmQ51VNLhR6Q==",
            "osx-arm64": "sha512-1jT2v9Ic8p1oLZSzH0YfxoVpfIOUC+dk1dN91ntIy6EYvD3A0JNFwwj/cqanjAzR6rsyZMfpj1mQ4UriOgca1g==",
            "osx-x64": "sha512-/PZaYmOxzJgZQ+3qFOaJyHnyUYwdBkA0RNM5CqYjGXjSiuBd5b64tYFEjwOt1am4AUAHQJc3FO85cLH6zZmZLA==",
            "win-arm64": "sha512-jTPPaQvzAppWdKTfYHr+0UZ24VVN6YETjdfMm7BOlQ+sZIy0YTle8fz0WCNRBaPYQ1f3654BJLYBDGutAflfkA==",
            "win-x64": "sha512-ytu1LlPqEKRn6OdlV81oJaB562eCEQLI4d1iTvIXbBFfMzklmhKXpnk8BRie11OVu7k8d/aceQAaY14V86xJOw==",
        },
        "Microsoft.NETCore.App.Host": {
            "linux-arm64": "sha512-bovgcXYmtzN0dBWHdb9xnMZTOFwJbok7HwKdsM1Va1lOCb+gWVyb9j7h67sRkEtLqNlzZLRBCYL/X9Bc16dJCQ==",
            "linux-x64": "sha512-VpQsMA90ZXQsgOBeftO6B8jn8iST0q+35441J3j774vbURa4zmcYkHa9qnJ4mCjC8qEgc4tlb1hDkQL+lAhGYw==",
            "osx-arm64": "sha512-1NhYu+9pwj+qff54k5ITl4CwvzPnZs/QR3P31nSD4HvzNjuKDrWCohF3E5eiiy0i8qUlgL1/FVOcFr5C0POyPA==",
            "osx-x64": "sha512-6/yVvLdrU9SJFW4hHDWb/WJsZFc4TIBuZT4VbsN2OcHJMaIRM/06/yeDLD4riVDufcl4tKN/vUgq6l91mNrvgg==",
            "win-arm64": "sha512-qM9Y+S9p8bVxpwVUX+9c2TLozO+CXoZwtfyJMJF0E9MaBtn/BOr9TfAug7IhpNKYutZGKQwCUBRFnNCYXqy/mA==",
            "win-x64": "sha512-/6II0JmwhmvrZANSajv+W8HmhJF5v5qMLTda9C5r1LlqhXsTQOE2uwq4huy3unq0Ajd0aNU4f69P2WHv542RJA==",
        },
    },
}

PLATFORMS = {
    "darwin_arm64": {
        "apphost_name": "apphost",
        "archive_ext": "tar.gz",
        "cpu": "@platforms//cpu:aarch64",
        "os": "@platforms//os:osx",
        "rid": "osx-arm64",
    },
    "darwin_x86_64": {
        "apphost_name": "apphost",
        "archive_ext": "tar.gz",
        "cpu": "@platforms//cpu:x86_64",
        "os": "@platforms//os:osx",
        "rid": "osx-x64",
    },
    "linux_arm64": {
        "apphost_name": "apphost",
        "archive_ext": "tar.gz",
        "cpu": "@platforms//cpu:aarch64",
        "os": "@platforms//os:linux",
        "rid": "linux-arm64",
    },
    "linux_x86_64": {
        "apphost_name": "apphost",
        "archive_ext": "tar.gz",
        "cpu": "@platforms//cpu:x86_64",
        "os": "@platforms//os:linux",
        "rid": "linux-x64",
    },
    "windows_arm64": {
        "apphost_name": "apphost.exe",
        "archive_ext": "zip",
        "cpu": "@platforms//cpu:aarch64",
        "os": "@platforms//os:windows",
        "rid": "win-arm64",
    },
    "windows_x86_64": {
        "apphost_name": "apphost.exe",
        "archive_ext": "zip",
        "cpu": "@platforms//cpu:x86_64",
        "os": "@platforms//os:windows",
        "rid": "win-x64",
    },
}

def version_to_tfm(version):
    """Derives target framework moniker from SDK version."""
    major = version.split(".")[0]
    return "net" + major + ".0"

def bazel_supports_path_mapping(bazel_version):
    """Whether this Bazel runs persistent workers with --experimental_output_paths=strip.

    Bazel 7 maps the worker's startup arguments but still starts an unsandboxed worker in the plain execroot,
    so its compiles can't find CscWorker.dll. Development builds report no version and count as new.

    Args:
      bazel_version: native.bazel_version, for example "9.3.1", "8.0.0rc1" or "".

    Returns:
      True from Bazel 8 on.
    """
    major = bazel_version.split(".")[0]
    return not major.isdigit() or int(major) >= 8

def _version_key(version):
    return [int(p) for p in version.split(".")]

def missing_sdk_hint(tfm):
    """What to add to MODULE.bazel when no toolchain matches a target framework.

    Names the newest SDK rules_csharp pins for the framework, else asks for a version with its checksums.
    Both only apply when dotnet_versions has no SDK for the framework.
    """
    known = [v for v in DOTNET_ARTIFACTS if version_to_tfm(v) == tfm]
    if known:
        return "If dotnet_versions of csharp.toolchain in MODULE.bazel has no {} SDK, add \"{}\" to it".format(
            tfm,
            max(known, key = _version_key),
        )
    if tfm:
        return "If dotnet_versions of csharp.toolchain in MODULE.bazel has no {} SDK, add its version to it along with its sdk_checksums".format(tfm)
    return "Add its .NET version to dotnet_versions of csharp.toolchain in MODULE.bazel along with its sdk_checksums"

def merge_dotnet_versions(root_versions, dep_versions):
    """Adds the SDKs dependencies ask for to the root module's SDKs.

    The root's version wins for each target framework it lists. For the others the
    newest version any dependency asks for wins, the way Bazel picks module versions.

    Args:
      root_versions: SDK versions of the root module.
      dep_versions: SDK versions of every dependency module, in any order.

    Returns:
      root_versions followed by one dependency version per target framework the root lacks.
    """
    root_tfms = [version_to_tfm(v) for v in root_versions]
    extra = {}
    for v in dep_versions:
        tfm = version_to_tfm(v)
        if tfm not in root_tfms and (tfm not in extra or _version_key(v) > _version_key(extra[tfm])):
            extra[tfm] = v
    return root_versions + sorted(extra.values(), key = _version_key)

def _resolve_netrc_auth(repository_ctx, urls):
    if repository_ctx.attr.netrc:
        netrc_data = read_netrc(repository_ctx, repository_ctx.attr.netrc)
    elif "NETRC" in repository_ctx.os.environ:
        netrc_data = read_netrc(repository_ctx, repository_ctx.os.environ["NETRC"])
    else:
        netrc_data = read_user_netrc(repository_ctx)
    auth_patterns = repository_ctx.attr.auth_patterns if hasattr(repository_ctx.attr, "auth_patterns") else {}
    return use_netrc(netrc_data, urls, auth_patterns)

# A checksummed archive extracts to the same files on any machine, so Bazel 8.3 and later can share the
# repository between output bases through the repo contents cache instead of extracting it into each one.
def _reproducible(repository_ctx):
    return repository_ctx.repo_metadata(reproducible = True) if hasattr(repository_ctx, "repo_metadata") else None

def _sdk_exec_impl(repository_ctx):
    version = repository_ctx.attr.dotnet_version
    rid = repository_ctx.attr.rid
    ext = repository_ctx.attr.archive_ext
    archive = "dotnet-sdk-{}-{}.{}".format(version, rid, ext)

    urls = list(repository_ctx.attr.urls)
    if not urls:
        urls = sdk_archive_urls(version, rid, ext)

    auth = _resolve_netrc_auth(repository_ctx, urls)
    type_ext = "zip" if ext == "zip" else "tar.gz"

    integrity = repository_ctx.attr.integrity if hasattr(repository_ctx.attr, "integrity") and repository_ctx.attr.integrity else ""
    sha256 = repository_ctx.attr.sha256 if hasattr(repository_ctx.attr, "sha256") and repository_ctx.attr.sha256 else ""

    if not integrity and not sha256:
        integrity = DOTNET_ARTIFACTS.get(version, {}).get(rid, "")

    if not integrity and not sha256:
        fail("No checksum for {}. Add it to sdk_checksums on the csharp.toolchain tag.".format(archive))

    download_kwargs = {
        "auth": auth,
        "type": type_ext,
        "url": urls,
    }
    if integrity:
        download_kwargs["integrity"] = integrity
    elif sha256:
        download_kwargs["sha256"] = sha256

    repository_ctx.download_and_extract(**download_kwargs)

    is_windows = "win" in rid
    dotnet_bin = "dotnet.exe" if is_windows else "dotnet"
    apphost_name = "apphost.exe" if is_windows else "apphost"

    csc_candidates = []
    sdk_dir = repository_ctx.path("sdk")
    if sdk_dir.exists:
        for v_dir in sdk_dir.readdir():
            cand = v_dir.get_child("Roslyn").get_child("bincore").get_child("csc.dll")
            if cand.exists:
                csc_candidates.append(cand)

    if not csc_candidates:
        fail("No sdk/*/Roslyn/bincore/csc.dll in the .NET SDK archive " + archive)

    build_content = """load("@rules_csharp//csharp/private:csc_worker.bzl", "csc_worker")

package(default_visibility = ["//visibility:public"])

exports_files(["{dotnet_bin}"])

filegroup(
    name = "dotnet_muxer",
    srcs = ["{dotnet_bin}"],
)

# Built by this SDK's csc on this SDK's platform, so an executor of any OS and CPU gets the same worker.
csc_worker(
    name = "csc_worker",
    compiler_files = [":csc_worker_files"],
    csc_dll = ":csc_dll",
    dotnet = "{dotnet_bin}",
    exec_compatible_with = ["{os}", "{cpu}"],
    refs = glob(["packs/Microsoft.NETCore.App.Ref/*/ref/*/*.dll"]),
)

filegroup(
    name = "csc_worker_files",
    srcs = glob([
        "{dotnet_bin}",
        "host/**",
        "shared/**",
        "sdk/*/Roslyn/bincore/**",
    ], allow_empty = True),
)

# What the SDK dotnet needs to run a framework-dependent app, such as the apphost patcher.
filegroup(
    name = "dotnet_runtime_files",
    srcs = glob([
        "{dotnet_bin}",
        "host/fxr/**",
        "shared/Microsoft.NETCore.App/**",
    ], allow_empty = True),
)

filegroup(
    name = "csc_dll",
    srcs = glob(["sdk/*/Roslyn/bincore/csc.dll"]),
)

# Writes and signs a macOS apphost the way dotnet build does.
filegroup(
    name = "host_model",
    srcs = glob(["sdk/*/Microsoft.NET.HostModel.dll"]),
)

# The CA analyzers and their AnalysisLevel configs that dotnet build passes to every .NET project.
filegroup(
    name = "net_analyzers",
    srcs = glob([
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/Microsoft.CodeAnalysis.NetAnalyzers.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/Microsoft.CodeAnalysis.CSharp.NetAnalyzers.dll",
        "sdk/*/Sdks/Microsoft.NET.Sdk/analyzers/build/config/analysislevel_*_default.globalconfig",
    ], allow_empty = True),
)

# The Razor source generator that the Web SDK passes when a project has .razor or .cshtml files.
filegroup(
    name = "razor_generator",
    srcs = glob(["sdk/*/Sdks/Microsoft.NET.Sdk.Razor/source-generators/*.dll"], allow_empty = True),
)

filegroup(
    name = "host_pack",
    srcs = glob(["packs/Microsoft.NETCore.App.Host.{rid}/*/runtimes/{rid}/native/{apphost_name}"], allow_empty = True),
)

filegroup(
    name = "runtime_pack",
    srcs = glob([
        "shared/Microsoft.NETCore.App/**",
        "shared/Microsoft.AspNetCore.App/**",
        "host/fxr/**",
    ], allow_empty = True),
)

filegroup(
    name = "sdk_files",
    srcs = glob(["**/*"]),
)
""".format(
        apphost_name = apphost_name,
        cpu = PLATFORMS[repository_ctx.attr.platform]["cpu"],
        dotnet_bin = dotnet_bin,
        os = PLATFORMS[repository_ctx.attr.platform]["os"],
        rid = rid,
    )

    repository_ctx.file("BUILD.bazel", build_content)
    return _reproducible(repository_ctx)

sdk_exec = repository_rule(
    doc = "Downloads and extracts a .NET SDK, the dotnet_exec_<version>_<platform> repository with the build tools that run on its platform.",
    implementation = _sdk_exec_impl,
    attrs = {
        "archive_ext": attr.string(
            default = "tar.gz",
            doc = "Archive file extension string.",
        ),
        "auth_patterns": attr.string_dict(
            doc = "Host to authentication pattern mappings.",
        ),
        "dotnet_version": attr.string(
            doc = ".NET SDK version string.",
            mandatory = True,
        ),
        "integrity": attr.string(
            doc = "Expected Subresource Integrity hash string.",
        ),
        "netrc": attr.label(
            doc = "Authentication netrc configuration file label.",
        ),
        "platform": attr.string(
            doc = "Platform moniker string.",
            mandatory = True,
        ),
        "rid": attr.string(
            doc = "Runtime identifier string.",
            mandatory = True,
        ),
        "sha256": attr.string(
            doc = "Expected SHA-256 integrity hash string.",
        ),
        "urls": attr.string_list(
            doc = "Ordered candidate download URL list.",
        ),
    },
)

def _dotnet_archive_impl(repository_ctx):
    repository_ctx.download_and_extract(
        auth = _resolve_netrc_auth(repository_ctx, repository_ctx.attr.urls),
        integrity = repository_ctx.attr.integrity,
        output = repository_ctx.attr.add_prefix,
        type = repository_ctx.attr.type,
        url = repository_ctx.attr.urls,
    )
    build = repository_ctx.attr.build_file_content
    if "{package_overrides}" in build:
        build = build.replace("{package_overrides}", repr(_package_overrides(repository_ctx)))
    repository_ctx.file("BUILD.bazel", build)
    return _reproducible(repository_ctx)

def _package_overrides(repository_ctx):
    # A targeting pack's data/PackageOverrides.txt lists the packages it replaces as id|version lines.
    f = repository_ctx.path(repository_ctx.attr.add_prefix).get_child("data").get_child("PackageOverrides.txt")
    overrides = {}
    if f.exists:
        for line in repository_ctx.read(f).splitlines():
            package, _, version = line.strip().partition("|")
            if version:
                overrides[package.lower()] = version
    return overrides

# http_archive only takes netrc as a path, so the packs and coverlet get the SDK's netrc label and auth_patterns through this.
dotnet_archive = repository_rule(
    doc = "Downloads a .NET pack, runtime or tool archive with the netrc and auth_patterns of the csharp.toolchain tag.",
    implementation = _dotnet_archive_impl,
    attrs = {
        "add_prefix": attr.string(
            doc = "Directory to extract the archive into.",
        ),
        "auth_patterns": attr.string_dict(
            doc = "Host to authentication pattern mappings.",
        ),
        "build_file_content": attr.string(
            doc = "BUILD.bazel file content.",
            mandatory = True,
        ),
        "integrity": attr.string(
            doc = "Expected Subresource Integrity hash string.",
            mandatory = True,
        ),
        "netrc": attr.label(
            doc = "Authentication netrc configuration file label.",
        ),
        "type": attr.string(
            doc = "Archive type, or empty to take it from the URL.",
        ),
        "urls": attr.string_list(
            doc = "Ordered candidate download URL list.",
            mandatory = True,
        ),
    },
)

def _csharp_toolchains_hub_impl(repository_ctx):
    lines = [
        "load(\"@bazel_skylib//:bzl_library.bzl\", \"bzl_library\")",
        "load(\"@rules_csharp//csharp/private:toolchain_impl.bzl\", \"csharp_toolchain\")",
        "package(default_visibility = [\"//visibility:public\"])",
        "",
        "bzl_library(name = \"defs_bzl\", srcs = [\"defs.bzl\"])",
        "",
    ]

    versions = repository_ctx.attr.dotnet_versions
    newest = max(versions, key = _version_key)
    default = repository_ctx.attr.default_version or newest

    # Binaries search only the dotnet directory next to the app, an option that the apphost of .NET 9
    # and later carries. Every target framework stamps that apphost, net8.0 included.
    if int(newest.split(".")[0]) < 9:
        fail("csharp.toolchain dotnet_versions needs an SDK of .NET 9 or later, whose apphost csharp_binary stamps for every target_framework. Got: {}.".format(", ".join(versions)))
    newest_slug = newest.replace(".", "_")

    # The Bazel that runs the build, since Bazel fetches the repo again when its version changes.
    supports_path_mapping = bazel_supports_path_mapping(native.bazel_version)
    for tfm in [""] + [version_to_tfm(v) for v in versions]:
        lines.append("""config_setting(
    name = "target_framework_{name}",
    flag_values = {{"@rules_csharp//csharp/settings:target_framework": "{tfm}"}},
)
""".format(name = tfm or "default", tfm = tfm))

    for version in versions:
        v_slug = version.replace(".", "_")
        tfm = version_to_tfm(version)
        target_settings = [tfm] + (["default"] if version == default else [])

        for exec_p, exec_info in PLATFORMS.items():
            for target_p, target_info in PLATFORMS.items():
                impl_name = "csharp_toolchain_{}_{}_{}".format(v_slug, exec_p, target_p)

                # Like dotnet build, every target framework compiles with the newest SDK, which takes the
                # framework's APIs from its reference pack. Those are the same for every RID, so they never
                # come from the target's SDK.

                # What the app runs on comes from its target's runtime and apphost, without the target's SDK when the versions are known.
                runtime_repo = "dotnet_runtime_{}_{}".format(v_slug, target_p) if version in repository_ctx.attr.runtime_versions else "dotnet_exec_{}_{}".format(v_slug, target_p)
                apphost_repo = "dotnet_apphost_{}_{}".format(newest_slug, target_p) if newest in repository_ctx.attr.runtime_versions else "dotnet_exec_{}_{}".format(newest_slug, target_p)
                tc_name = "toolchain_{}_{}_{}".format(v_slug, exec_p, target_p)

                lines.append("""csharp_toolchain(
    name = "{impl_name}",
    dotnet_muxer = "@dotnet_exec_{newest_slug}_{exec_p}//:dotnet_muxer",
    csc_dll = "@dotnet_exec_{newest_slug}_{exec_p}//:csc_dll",
    csc_worker = "@dotnet_exec_{newest_slug}_{exec_p}//:csc_worker",
    csc_worker_files = ["@dotnet_exec_{newest_slug}_{exec_p}//:csc_worker_files"],
    dotnet_runtime_files = ["@dotnet_exec_{newest_slug}_{exec_p}//:dotnet_runtime_files"],
    ref_pack = ["@{ref}//:ref_pack"],
    ref_pack_analyzers = ["@{ref}//:ref_pack_analyzers"],
    aspnetcore_ref_pack = ["@{aspnetcore_ref}//:aspnetcore_ref_pack"],
    aspnetcore_ref_pack_analyzers = ["@{aspnetcore_ref}//:aspnetcore_ref_pack_analyzers"],
    package_overrides = "@{ref}//:package_overrides",
    aspnetcore_package_overrides = "@{aspnetcore_ref}//:package_overrides",
    host_model = "@dotnet_exec_{newest_slug}_{exec_p}//:host_model",
    host_pack = "@{apphost_repo}//:host_pack",
    runtime_muxer = "@{runtime_repo}//:dotnet_muxer",
    runtime_pack = ["@{runtime_repo}//:runtime_pack"],
    sdk_files = ["@dotnet_exec_{newest_slug}_{exec_p}//:sdk_files"],
    target_framework = "{tfm}",
    target_rid = "{target_rid}",
    host_rid = "{host_rid}",
    net_analyzers = ["@dotnet_exec_{newest_slug}_{exec_p}//:net_analyzers"],
    razor_generator = ["@dotnet_exec_{newest_slug}_{exec_p}//:razor_generator"],
    sdk_version = "{newest}",
    supports_path_mapping = {supports_path_mapping},
)
""".format(
                    aspnetcore_ref = "dotnet_aspnetcore_ref_" + v_slug,
                    apphost_repo = apphost_repo,
                    exec_p = exec_p,
                    host_rid = exec_info["rid"],
                    impl_name = impl_name,
                    newest = newest,
                    newest_slug = newest_slug,
                    supports_path_mapping = supports_path_mapping,
                    ref = "dotnet_ref_" + v_slug,
                    runtime_repo = runtime_repo,
                    target_p = target_p,
                    target_rid = target_info["rid"],
                    tfm = tfm,
                    v_slug = v_slug,
                ))

                for setting in target_settings:
                    lines.append("""toolchain(
    name = "{tc_name}",
    toolchain_type = "@rules_csharp//csharp:toolchain_type",
    toolchain = ":{impl_name}",
    exec_compatible_with = [
        "{exec_os}",
        "{exec_cpu}",
    ],
    target_compatible_with = [
        "{target_os}",
        "{target_cpu}",
    ],
    target_settings = [":target_framework_{setting}"],
)
""".format(
                        exec_cpu = exec_info["cpu"],
                        exec_os = exec_info["os"],
                        impl_name = impl_name,
                        setting = setting,
                        target_cpu = target_info["cpu"],
                        target_os = target_info["os"],
                        tc_name = tc_name if setting == tfm else tc_name + "_default",
                    ))

    repository_ctx.file("BUILD.bazel", "\n".join(lines))
    repository_ctx.file("defs.bzl", "DEFAULT_TARGET_FRAMEWORK = \"{}\"\nSUPPORTS_PATH_MAPPING = {}\n".format(version_to_tfm(default), supports_path_mapping))

csharp_toolchains_hub = repository_rule(
    doc = "Generates toolchain target declarations for all platform combinations.",
    implementation = _csharp_toolchains_hub_impl,
    attrs = {
        "default_version": attr.string(
            doc = "Version whose target framework applies to targets with no target_framework. Defaults to the newest in dotnet_versions.",
        ),
        "dotnet_versions": attr.string_list(
            default = ["8.0.428", "9.0.321", "10.0.116"],
            doc = "Supported .NET SDK version strings.",
        ),
        "runtime_versions": attr.string_list(
            doc = "SDK versions whose runtime and apphost have the repositories dotnet_runtime_<version>_<platform> and dotnet_apphost_<version>_<platform>. The others run on the files in the target platform's SDK.",
        ),
    },
)
