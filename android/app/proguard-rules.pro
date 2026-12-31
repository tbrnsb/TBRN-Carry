# ML Kit creates the registrars named in the merged manifest by reflection.
# Its dependency rules retain class names but R8 can strip their constructors.
-keep class com.google.mlkit.** implements com.google.firebase.components.ComponentRegistrar {
    public <init>();
}
