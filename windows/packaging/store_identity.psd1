# store_identity.psd1 -- Public Microsoft Store identity for Zedu Desktop.
#
# Copied from Partner Center: Zedu -> Product management -> Product identity.
# These values are public (they ship inside every package manifest), so they
# are safe to commit. Build a Store package with:
#
#   .\windows\packaging\package_msix.ps1 -Store -Version 1.2.3.0
#
# Store packages are uploaded UNSIGNED; Microsoft signs them. Each upload must
# have a higher version than the last one, and the last part must be 0.
#
# Private values (only needed to submit automatically with the msstore CLI or
# the Store submission API) are NOT kept here. Keep them in a KEY=value file
# outside the repo, in user environment variables or in CI secrets, never in
# the repo.
#
#   ZEDU_STORE_TENANT_ID       Entra ID (Azure AD) tenant ID
#   ZEDU_STORE_CLIENT_ID       Entra ID app (client) ID linked in Partner Center
#   ZEDU_STORE_CLIENT_SECRET   Secret for that app
#   ZEDU_STORE_SELLER_ID       Partner Center seller ID
@{
    # Package/Identity/Name -> package_msix.ps1 -IdentityName
    IdentityName         = 'Emerjent.Zedu'
    # Package/Identity/Publisher -> package_msix.ps1 -Publisher
    Publisher            = 'CN=49A3A71E-5A28-478F-959C-B6FE1C4A44F2'
    # Package/Properties/PublisherDisplayName -> -PublisherDisplayName
    PublisherDisplayName = 'Emerj LLC'
    # Reserved app name in Partner Center -> -DisplayName
    DisplayName          = 'Zedu'

    # Derived values, for reference only (not written to the manifest).
    PackageFamilyName    = 'Emerjent.Zedu_tg4xzaap5qcye'
    PackageSid           = 'S-1-15-2-2036859290-372039101-3390375762-1653160368-3058028524-2258626201-2465358643'

    # Store listing.
    StoreId              = '9P1TLHV8159B'
    StoreUrl             = 'https://apps.microsoft.com/detail/9P1TLHV8159B'
    StoreProtocolLink    = 'ms-windows-store://pdp/?productid=9P1TLHV8159B'
    MsaAppId             = '9531979b-d3d7-4fa2-a35b-d81d131da92f'
}
